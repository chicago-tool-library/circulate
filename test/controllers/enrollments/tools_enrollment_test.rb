require "test_helper"

module Enrollments
  class ToolsEnrollmentTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      ENV["FEATURE_ACCOUNT_FIRST_SIGNUP"] = "on"
      create(:document)
      create(:agreement_document)
      @user = create(:user)
      @member_params = {
        full_name: "Nora Quill", preferred_name: "Nora", phone_number: "3125550100", postal_code: "60609", address1: "1 N. Michigan Ave"
      }
    end

    teardown do
      ENV["FEATURE_ACCOUNT_FIRST_SIGNUP"] = "off"
    end

    def enroll_up_to(step)
      sign_in @user
      @enrollment = create(:enrollment, user: @user)
      return if step == :orientation
      @enrollment.update!(orientation_completed_at: Time.current)
      return if step == :profile
      @member = create(:member, user: @user, email: @user.email)
      return if step == :demographics
      DemographicResponse.create!(member: @member)
      return if step == :agreement
      @member.acceptances.create!(terms: "1")
    end

    def stub_order(amount: nil, error: nil, &block)
      result = amount ? Result.success(amount) : Result.failure(error)
      checkout = Object.new
      checkout.define_singleton_method(:fetch_order) { |order_id:| result }
      SquareCheckout.stub(:new, checkout, &block)
    end

    test "joins from an account, one step at a time" do
      sign_in @user

      get enrollment_program_url("tools")
      assert_select "form[action='#{enrollment_program_path("tools")}']"

      assert_difference("Enrollment.count", 1) { post enrollment_program_url("tools") }
      assert_redirected_to enrollment_orientation_url("tools")
      follow_redirect!
      assert_select "form[action='#{enrollment_orientation_path("tools")}']"

      post enrollment_orientation_url("tools")
      assert_redirected_to enrollment_profile_url("tools")
      follow_redirect!
      assert_select "form p", @user.email
      assert_select "input[name='member[email]']", count: 0

      assert_difference("Member.count", 1) do
        patch enrollment_profile_url("tools"), params: {member: @member_params.merge(email: "someone-else@example.com")}
      end
      assert_redirected_to enrollment_demographics_url("tools")
      member = @user.reload.member
      assert_equal @user.email, member.email
      assert_equal "Nora Quill", member.full_name

      follow_redirect!
      patch enrollment_demographics_url("tools"), params: {demographics: {age_range: "35 to 44", race_ethnicity: ["", "Asian"], heard_from: ""}}
      assert_redirected_to enrollment_agreement_url("tools")
      assert_equal({"age_range" => "35 to 44", "race_ethnicity" => ["Asian"]}, member.reload.demographic_response.answers)

      follow_redirect!
      post enrollment_agreement_url("tools"), params: {agreement_acceptance: {terms: "1"}}
      assert_redirected_to enrollment_payment_url("tools")
      follow_redirect!
      assert_select "form[action='#{skip_enrollment_payment_path("tools")}']"

      perform_enqueued_jobs do
        post skip_enrollment_payment_url("tools")
      end
      assert_redirected_to enrollment_confirmation_url("tools")
      assert member.reload.pending_membership
      assert_equal ["Welcome"], ActionMailer::Base.deliveries.last(1).map { |mail| mail.subject[/\AWelcome/] }

      follow_redirect!
      assert_response :success
      assert_select ".main", "You've joined the tool library!"
      assert_select "li", text: /Confirm your email address/, count: 0
    end

    test "comes back to the step they left off on" do
      enroll_up_to :agreement

      get enrollment_program_url("tools")
      assert_redirected_to enrollment_agreement_url("tools")
    end

    test "can't skip ahead" do
      enroll_up_to :profile

      get enrollment_payment_url("tools")
      assert_redirected_to enrollment_profile_url("tools")
      get enrollment_confirmation_url("tools")
      assert_redirected_to enrollment_profile_url("tools")
    end

    test "can go back and fix their profile without repeating later steps" do
      enroll_up_to :payment

      get enrollment_profile_url("tools")
      assert_select ".main", /still right/
      assert_no_difference("Member.count") do
        patch enrollment_profile_url("tools"), params: {member: @member_params}
      end
      assert_redirected_to enrollment_payment_url("tools")
      assert_equal "Nora Quill", @member.reload.full_name
    end

    test "shows what's wrong with a profile" do
      enroll_up_to :profile

      patch enrollment_profile_url("tools"), params: {member: @member_params.merge(postal_code: "")}
      assert_response :unprocessable_content
      assert_select ".has-error"
      refute @user.reload.member
    end

    test "can leave every background question blank" do
      enroll_up_to :demographics

      patch enrollment_demographics_url("tools")
      assert_redirected_to enrollment_agreement_url("tools")
      assert_equal({}, @member.reload.demographic_response.answers)
    end

    test "has to accept the agreement" do
      enroll_up_to :agreement

      post enrollment_agreement_url("tools"), params: {agreement_acceptance: {terms: "0"}}
      assert_response :unprocessable_content
      refute @member.acceptances.exists?
    end

    test "asks the quiz before finishing the rules" do
      Library.first.update!(orientation_enabled: true)
      question = create(:quiz_question)
      enroll_up_to :orientation

      get enrollment_orientation_url("tools")
      assert_select "a[href='#{enrollment_quiz_path("tools")}']", "Continue"

      post enrollment_orientation_url("tools")
      assert_redirected_to enrollment_quiz_url("tools")
      refute @enrollment.reload.orientation_completed_at

      post enrollment_quiz_question_url("tools", 1), params: {choice_id: question.choices.first.id}
      follow_redirect!
      assert_select "form[action='#{enrollment_orientation_url("tools")}']"

      post enrollment_orientation_url("tools")
      assert_redirected_to enrollment_profile_url("tools")
      assert @enrollment.reload.orientation_completed_at
    end

    test "pays online" do
      enroll_up_to :payment

      stub_order(amount: Money.new(4200)) do
        assert_difference "Membership.count" => 1, "Adjustment.count" => 2 do
          get callback_enrollment_payment_url("tools"), params: {orderId: "order-1"}
        end
      end
      assert_redirected_to enrollment_confirmation_url("tools")
      assert @enrollment.reload.completed?

      follow_redirect!
      assert_select "strong", /\$42.00/
    end

    test "a repeated payment callback changes nothing" do
      enroll_up_to :payment

      stub_order(amount: Money.new(4200)) do
        get callback_enrollment_payment_url("tools"), params: {orderId: "order-1"}
        assert_no_difference ["Membership.count", "Adjustment.count"] do
          get callback_enrollment_payment_url("tools"), params: {orderId: "order-1"}
        end
      end
      assert_redirected_to enrollment_confirmation_url("tools")
    end

    test "someone else's payment doesn't count" do
      Membership.create_for_member(create(:member), amount: Money.new(4200), square_transaction_id: "order-1", source: "square")
      enroll_up_to :payment

      assert_no_difference ["Membership.count", "Adjustment.count"] do
        get callback_enrollment_payment_url("tools"), params: {orderId: "order-1"}
      end
      assert_redirected_to enrollment_payment_url("tools")
      refute @enrollment.reload.completed?
    end

    test "a payment that can't be confirmed leaves them on the payment step" do
      enroll_up_to :payment

      stub_order(error: [{code: "ERROR_CODE"}]) do
        assert_no_difference "Membership.count" do
          get callback_enrollment_payment_url("tools"), params: {orderId: "order-1"}
        end
      end
      assert_redirected_to enrollment_payment_url("tools")
      follow_redirect!
      assert_select ".toast-error", /couldn't confirm your payment/
    end

    test "waits a while for Square to find the order" do
      enroll_up_to :payment

      stub_order(error: [{code: "NOT_FOUND"}]) do
        PaymentsController::MAX_ORDER_LOOKUPS.times do
          get callback_enrollment_payment_url("tools"), params: {orderId: "order-1"}
          assert_response :success
        end
        get callback_enrollment_payment_url("tools"), params: {orderId: "order-1"}
        assert_redirected_to enrollment_payment_url("tools")
      end
    end

    test "redeems a gift membership" do
      gift_membership = create(:gift_membership)
      enroll_up_to :payment

      get new_enrollment_redemption_url("tools")
      assert_response :success

      post enrollment_redemption_url("tools"), params: {gift_membership_redemption_form: {code: gift_membership.code.value}}
      assert_redirected_to enrollment_confirmation_url("tools")
      assert_equal @member.reload.pending_membership, gift_membership.reload.membership
    end

    test "current members don't enroll again" do
      sign_in create(:verified_member_with_membership).user

      assert_no_difference("Enrollment.count") { post enrollment_program_url("tools") }
      assert_redirected_to account_home_url
    end

    test "past members renew instead" do
      member = create(:complete_member)
      create(:membership, member:, started_at: 2.years.ago, ended_at: 1.year.ago)
      sign_in member.user

      get enrollment_program_url("tools")
      assert_redirected_to renewal_url
    end

    test "signed-out visitors make an account and come right back" do
      get enrollment_program_url("tools")
      assert_redirected_to new_signup_account_url

      post signup_account_url, params: {
        account_signup_form: {email: "new@example.com", password: "password", password_confirmation: "password"}
      }
      assert_redirected_to enrollment_program_url("tools")
    end

    test "signed-out visitors with an account sign in and come right back" do
      get enrollment_program_url("tools")
      get new_user_session_url, headers: {"Referer" => new_signup_account_url}
      post user_session_url, params: {user: {email: @user.email, password: "password"}}
      assert_redirected_to enrollment_program_url("tools")
    end

    test "doesn't exist while account-first signup is off" do
      sign_in @user

      FeatureFlags.stub(:account_first_signup_enabled?, false) do
        get enrollment_program_url("tools")
      end
      assert_response :not_found
    end

    test "asking for a tool leads to joining first" do
      item = create(:item)
      enroll_up_to :payment

      get item_url(item)
      assert_select "form[action='#{account_holds_path}']", count: 0

      assert_no_difference("Hold.count") { post account_holds_url, params: {item_id: item.id} }
      assert_redirected_to enrollment_program_url("tools")
    end
  end
end
