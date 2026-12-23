require "test_helper"
require "test_helpers/payments_helper"

module Admin
  module Members
    class CounterPaymentsControllerTest < ActionDispatch::IntegrationTest
      include Devise::Test::IntegrationHelpers
      include PaymentsHelper

      setup do
        @member = create(:verified_member)
        create(:fine_adjustment, member: @member, amount_cents: -1000)
        sign_in create(:user, role: "staff")
      end

      test "records the sale with the amount Square reports" do
        stub_square_sale(square_payment(id: "sale_1", amount: 1000))

        post admin_member_counter_payments_url(@member), params: {square_payment_id: "sale_1", amount: "1"}

        assert_redirected_to admin_member_memberships_url(@member)
        payment = @member.adjustments.payment.sole
        assert_equal ["square", "sale_1", Money.new(1000)], [payment.payment_source, payment.square_payment_id, payment.amount]
        assert_equal Money.new(0), @member.account_balance
      end

      test "won't record one sale for two members, and leaves no donation behind" do
        create(:square_payment_adjustment, square_payment_id: "sale_1")
        stub_square_sale(square_payment(id: "sale_1", amount: 5000))

        assert_no_difference "Adjustment.count" do
          post admin_member_counter_payments_url(@member), params: {square_payment_id: "sale_1"}
        end
        assert_equal "That sale has already been recorded.", flash[:error]
      end

      test "records nothing when Square can't confirm the sale" do
        stub_square_failure

        assert_no_difference "Adjustment.count" do
          post admin_member_counter_payments_url(@member), params: {square_payment_id: "sale_1"}
        end
        assert_match "nothing was recorded", flash[:error]
      end

      test "is only for staff" do
        sign_in @member.user

        assert_no_difference "Adjustment.count" do
          post admin_member_counter_payments_url(@member), params: {square_payment_id: "sale_1"}
        end
        assert_redirected_to root_url
      end
    end
  end
end
