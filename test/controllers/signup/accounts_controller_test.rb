require "test_helper"

module Signup
  class AccountsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    def with_account_first_signup(&block)
      FeatureFlags.stub(:account_first_signup_enabled?, true, &block)
    end

    def account_params(**overrides)
      {account_signup_form: {email: "Nora@example.com", password: "password", password_confirmation: "password", **overrides}}
    end

    test "signup starts with an account" do
      create(:agreement_document)

      with_account_first_signup do
        get signup_url
        assert_redirected_to new_signup_account_url

        follow_redirect!
        assert_response :success
        assert_select "form[action='#{signup_account_path}']"
      end
    end

    test "creates a user without a member and signs them in before they confirm" do
      with_account_first_signup do
        assert_difference "User.count" => 1, "Member.count" => 0, "ActionMailer::Base.deliveries.count" => 1 do
          post signup_account_url, params: account_params
        end
        assert_redirected_to account_home_url

        user = User.last
        assert_equal "nora@example.com", user.email
        assert_equal "member", user.role
        assert_equal user, controller.current_user
        refute user.confirmed?
      end
    end

    test "asks people to confirm their email and can send the link again" do
      user = create(:member, user: create(:member_user, :unconfirmed)).user

      with_account_first_signup do
        sign_in user
        get account_home_url
        assert_select ".confirm-email", /#{user.email}/

        assert_difference "ActionMailer::Base.deliveries.count" => 1 do
          post user_confirmation_url, params: {user: {email: user.email}}
        end
        assert_redirected_to account_home_url
      end
    end

    test "stops letting people in after a week without confirming" do
      user = create(:member_user, :unconfirmed)

      with_account_first_signup do
        assert user.active_for_authentication?
        travel_to(User::UNCONFIRMED_ACCESS_PERIOD.from_now + 1.minute) do
          refute user.active_for_authentication?
        end
      end

      refute user.active_for_authentication?
    end

    test "explains what's wrong with the form" do
      with_account_first_signup do
        assert_no_difference "User.count" do
          post signup_account_url, params: account_params(password_confirmation: "passwrod")
        end
        assert_response :unprocessable_content
        assert_select ".has-error", /doesn't match/
      end
    end

    test "doesn't create a second account for an email" do
      create(:user, email: "nora@example.com")

      with_account_first_signup do
        assert_no_difference "User.count" do
          post signup_account_url, params: account_params
        end
        assert_select ".has-error", /has already been taken/
      end
    end

    test "sends a member without a login to the library" do
      create(:member, email: "nora@example.com", user: nil)

      with_account_first_signup do
        assert_no_difference "User.count" do
          post signup_account_url, params: account_params
        end
        assert_select ".has-error", /already belongs to a member/
      end
    end

    test "signed-in people go to their account" do
      sign_in create(:member, :with_user).user

      with_account_first_signup do
        get new_signup_account_url
        assert_redirected_to account_home_url
      end
    end

    test "doesn't exist while the feature is off" do
      get new_signup_account_url
      assert_response :not_found

      assert_no_difference "User.count" do
        post signup_account_url, params: account_params
      end
    end
  end
end
