require "test_helper"
require "test_helpers/payments_helper"

module Admin
  module Members
    class CardChargesControllerTest < ActionDispatch::IntegrationTest
      include Devise::Test::IntegrationHelpers
      include PaymentsHelper

      setup do
        @member = create(:verified_member)
        @member.user.update!(stripe_customer_id: "cus_1")
        @card = create(:payment_method, :active, user: @member.user, stripe_id: "pm_1")
        create(:fine_adjustment, member: @member, amount_cents: -1000)
        sign_in create(:user, role: "staff")
      end

      test "charges the saved card and records it" do
        stub_stripe_charge(id: "pi_123", amount: 1000)

        charge

        assert_redirected_to admin_member_memberships_url(@member)
        assert_requested(:post, STRIPE_PAYMENT_INTENTS_URL) do |sent|
          body = Rack::Utils.parse_nested_query(sent.body)
          assert_equal ["1000", "usd", "cus_1", "pm_1", "true", "true"],
            body.values_at("amount", "currency", "customer", "payment_method", "off_session", "confirm")
          assert_equal @member.id.to_s, body.dig("metadata", "circulate_member_id")
          assert_equal "card-charge-#{@member.id}-token", sent.headers["Idempotency-Key"]
        end

        payment = @member.adjustments.payment.sole
        assert_equal ["stripe", "pi_123", Money.new(1000)], [payment.payment_source, payment.stripe_payment_intent_id, payment.amount]
        assert_equal Money.new(0), @member.account_balance
      end

      test "submitting the same attempt twice records it once" do
        stub_stripe_charge(id: "pi_123")

        assert_difference -> { @member.adjustments.payment.count }, 1 do
          2.times { charge }
        end
        assert_redirected_to admin_member_memberships_url(@member)
        assert_equal Money.new(0), @member.account_balance
      end

      test "a decline records nothing and the next try is a new attempt" do
        stub_stripe_decline

        assert_no_difference("Adjustment.count") { charge }

        assert_equal "The card was not charged: Your card was declined.", flash[:error]
        assert_redirected_to new_admin_member_payment_url(@member)
      end

      test "after a dropped connection the next try reuses the attempt's token" do
        stub_request(:post, STRIPE_PAYMENT_INTENTS_URL).to_timeout
        stub_square_sales

        assert_no_difference("Adjustment.count") { charge }
        follow_redirect!

        assert_select ".toast-error", /couldn't confirm this charge/
        assert_select "#card-charge input[name='admin_card_charge[token]'][value='token']"
        assert_select "#card-charge input[name='admin_card_charge[amount_dollars]'][value='10.00']"
      end

      test "a charge that hasn't gone through isn't recorded" do
        stub_stripe_charge(status: "processing")

        assert_no_difference("Adjustment.count") { charge }
        assert_match "couldn't confirm", flash[:error]
      end

      test "won't charge someone else's card" do
        request = stub_stripe_charge

        charge(payment_method_id: create(:payment_method, :active).id)

        assert_response :not_found
        assert_not_requested request
      end

      test "won't charge a removed card" do
        request = stub_stripe_charge

        charge(payment_method_id: create(:payment_method, :detached, user: @member.user).id)

        assert_response :not_found
        assert_not_requested request
      end

      test "won't charge a very large amount" do
        request = stub_stripe_charge

        charge(amount_dollars: "5000")

        assert_redirected_to new_admin_member_payment_url(@member)
        assert_not_requested request
      end

      private

      def charge(**overrides)
        post admin_member_card_charges_url(@member), params: {
          admin_card_charge: {amount_dollars: "10.00", payment_method_id: @card.id, token: "token"}.merge(overrides)
        }
      end
    end
  end
end
