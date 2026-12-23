require "test_helper"

module Account
  class PaymentMethodsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @user = create(:member_user)
      sign_in @user
    end

    test "someone who hasn't joined anything can see and add cards" do
      card = create(:payment_method, :active, user: @user)

      FeatureFlags.stub :account_first_signup_enabled?, true do
        get account_payment_methods_url
        assert_response :success
        assert_select "#payment-method-#{card.id}"
        assert_select ".navigation-links a", text: "Payment Methods"

        checkout = Minitest::Mock.new
        checkout.expect :prepare_to_collect_payment_info, Result.success("seti_secret"), [@user]
        StripeCheckout.stub :build, checkout do
          get new_account_payment_method_url
        end
        assert_response :success
        assert_select "#payment-form[data-stripe-intent-secret-value='seti_secret']"
      end
    end

    test "needs a member record while account-first signup is off" do
      get account_payment_methods_url
      assert_redirected_to root_path
    end
  end
end
