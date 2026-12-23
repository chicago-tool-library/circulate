require "test_helper"

module Account
  class HomeControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @user = create(:user)
      @member = create(:member, user: @user)

      sign_in @user
    end

    test "shows nothing with an active membership" do
      create(:membership, member: @member, started_at: 1.week.ago, ended_at: 51.weeks.since)

      get account_home_url
      assert_response :success
    end

    test "shows a message when a membership has less than 30 days left" do
      create(:membership, member: @member, started_at: 336.days.ago, ended_at: 29.days.since)

      get account_home_url
      assert_response :success

      assert_select "div.toast", /Your membership ends on/
      assert_select "a.btn-default", "Renew Membership"
    end

    test "shows a message when a membership has ended" do
      create(:membership, member: @member, started_at: 366.days.ago, ended_at: 1.days.ago)

      get account_home_url
      assert_response :success

      assert_select "div.toast", /Your membership ended on/
      assert_select "a.btn-default", "Renew Membership"
    end

    test "signs out and redirects when a user has no member record" do
      orphan = create(:member_user)
      sign_in orphan

      get account_home_url

      assert_redirected_to root_path
      assert_match(/problem with your account/i, flash[:alert])
      assert_nil controller.current_user, "expected the orphan user to be signed out"
    end

    test "asks a user with no member record what they'd like to do" do
      FeatureFlags.stub :account_first_signup_enabled?, true do
        sign_in create(:member_user)

        get account_home_url

        assert_response :success
        assert_select "#program-tools"
        assert_select "#program-camping"
        assert_select ".navigation-links a", text: "Get Started"
        assert_select ".navigation-links a", text: "Loans", count: 0
        assert_select ".navigation-links a", text: "Profile", count: 0
      end
    end

    test "sends a user with no member record home from pages that need one" do
      FeatureFlags.stub :account_first_signup_enabled?, true do
        user = create(:member_user)
        sign_in user

        [account_loans_url, account_holds_url, account_member_url, account_reservations_url].each do |url|
          get url
          assert_redirected_to account_home_url
          assert_equal user, controller.current_user
        end
      end
    end

    test "shows updates on the home page" do
      create(:library_update, published: true, body: "some good news")
      create(:library_update, published: false, body: "some old news")

      get account_home_url

      assert_match "some good news", response.body
      refute_match "some old news", response.body
    end

    test "shows a message when the member has recently been approved to borrow C-Tools" do
      approval = create(:borrow_policy_approval, :approved, member: @member, updated_at: 13.days.ago)

      get account_home_url

      assert_match "You have been approved to borrow", response.body
      assert_match "#{approval.borrow_policy.code}-Tools", response.body
    end

    test "does not show a message when the member has not been recently approved" do
      approved = create(:borrow_policy_approval, :approved, member: @member, updated_at: 15.days.ago)
      requested = create(:borrow_policy_approval, :requested, member: @member, updated_at: 13.days.ago)

      get account_home_url

      refute_match "You have been approved to borrow", response.body
      refute_match "#{approved.borrow_policy.code}-Tools", response.body
      refute_match "#{requested.borrow_policy.code}-Tools", response.body
    end
  end
end
