require "test_helper"

module Enrollments
  class CampingEnrollmentTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      ENV["FEATURE_ACCOUNT_FIRST_SIGNUP"] = "on"
      create(:agreement_document)
      @user = create(:user)
    end

    teardown do
      ENV["FEATURE_ACCOUNT_FIRST_SIGNUP"] = "off"
    end

    def enroll_up_to_card
      sign_in @user
      @enrollment = create(:enrollment, user: @user, program: "camping")
      @member = create(:member, user: @user, email: @user.email)
      DemographicResponse.create!(member: @member)
      @member.acceptances.create!(terms: "1")
    end

    def stub_stripe(intent: Result.success("secret_123"), saves_card: false, &block)
      checkout = Object.new
      checkout.define_singleton_method(:prepare_to_collect_payment_info) { |user| intent }
      checkout.define_singleton_method(:sync_payment_methods) do |user|
        FactoryBot.create(:payment_method, user:) if saves_card
      end
      StripeCheckout.stub(:build, checkout, &block)
    end

    test "signs up without the tool library's rules, quiz, or membership" do
      sign_in @user

      get enrollment_program_url("camping")
      assert_select "h5", "How It Works"

      post enrollment_program_url("camping")
      assert_redirected_to enrollment_profile_url("camping")
      follow_redirect!
      assert_select ".step-item", text: "Rules", count: 0
      assert_select ".step-item", text: "Card"
      assert_select "textarea[name='member[desires]']", count: 0

      patch enrollment_profile_url("camping"), params: {
        member: {full_name: "Nora Quill", phone_number: "3125550100", postal_code: "60609", address1: "1 N. Michigan Ave"}
      }
      assert_redirected_to enrollment_demographics_url("camping")
      patch enrollment_demographics_url("camping")
      assert_redirected_to enrollment_agreement_url("camping")

      post enrollment_agreement_url("camping"), params: {agreement_acceptance: {terms: "1"}}
      assert_redirected_to enrollment_card_url("camping")

      stub_stripe do
        get enrollment_card_url("camping")
      end
      assert_select "form[data-stripe-intent-secret-value='secret_123'][data-stripe-return-url-value='#{callback_enrollment_card_url("camping")}']"
      assert_select "script[src^='https://js.stripe.com']"

      assert_no_difference "Membership.count" do
        stub_stripe(saves_card: true) do
          get callback_enrollment_card_url("camping")
        end
      end
      assert_redirected_to enrollment_confirmation_url("camping")
      assert @user.enrollment_in("camping").completed?

      follow_redirect!
      assert_select ".main", "You're ready to rent camping gear!"
      assert_select "a[href='#{item_pools_path}']"
    end

    test "stays on the card step when no card was saved" do
      enroll_up_to_card

      stub_stripe do
        get callback_enrollment_card_url("camping")
        assert_redirected_to enrollment_card_url("camping")
        follow_redirect!
      end
      assert_select ".toast-error", /wasn't saved/
      refute @enrollment.reload.completed?
    end

    test "can finish without a card" do
      enroll_up_to_card

      post enrollment_card_url("camping")
      assert_redirected_to enrollment_confirmation_url("camping")
      assert @enrollment.reload.completed?
    end

    test "can finish while Stripe is down" do
      enroll_up_to_card

      stub_stripe(intent: Result.failure("Stripe is down")) do
        get enrollment_card_url("camping")
      end
      assert_response :success
      assert_select "form[data-controller='stripe']", count: 0
      assert_select "form[action='#{enrollment_card_path("camping")}']"
    end

    test "offers the card they already have" do
      enroll_up_to_card
      create(:payment_method, user: @user, last_four: "4242")

      get enrollment_card_url("camping")
      assert_select ".saved-card", /4242/
    end

    test "skips the card step when card payments are off" do
      enroll_up_to_card

      FeatureFlags.stub(:stripe_payments_enabled?, false) do
        get enrollment_program_url("camping")
      end
      assert_redirected_to enrollment_confirmation_url("camping")
      assert @enrollment.reload.completed?
    end

    test "tool members only do the steps they haven't done yet" do
      member = create(:verified_member_with_membership)
      member.acceptances.create!(terms: "1")
      sign_in member.user

      post enrollment_program_url("camping")
      assert_redirected_to enrollment_demographics_url("camping")
      patch enrollment_demographics_url("camping")
      assert_redirected_to enrollment_card_url("camping")
    end

    test "camping renters can join the tool library later" do
      enroll_up_to_card
      @enrollment.update!(completed_at: Time.current)

      get account_home_url
      assert_response :success
      assert_select "#program-camping", /ready to reserve/
      assert_select "#program-tools a[href='#{enrollment_program_path("tools")}']", "Get Started"

      create(:document)
      post enrollment_program_url("tools")
      post enrollment_orientation_url("tools")
      assert_redirected_to enrollment_payment_url("tools")
    end

    test "reserving gear takes signing up first" do
      create(:item_pool)
      member = create(:verified_member_with_membership)
      sign_in member.user

      get item_pool_url(ItemPool.last)
      assert_select ".reserve-item-form a[href='#{enrollment_program_path("camping")}']"
      get new_account_reservation_url
      assert_redirected_to enrollment_program_url("camping")
      get account_reservations_url
      assert_response :success

      create(:enrollment, :completed, user: member.user, program: "camping")
      get new_account_reservation_url
      assert_response :success
    end

    test "members reserve gear as before while account-first signup is off" do
      sign_in create(:verified_member_with_membership).user

      FeatureFlags.stub(:account_first_signup_enabled?, false) do
        get new_account_reservation_url
      end
      assert_response :success
    end
  end
end
