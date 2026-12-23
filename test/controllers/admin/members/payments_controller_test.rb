require "test_helper"
require "test_helpers/payments_helper"

module Admin
  module Members
    class PaymentsControllerTest < ActionDispatch::IntegrationTest
      include Devise::Test::IntegrationHelpers
      include PaymentsHelper

      setup do
        @member = create(:verified_member)
        create(:fine_adjustment, member: @member, amount_cents: -1350)
        sign_in create(:user, role: "staff")
      end

      test "offers the member's active cards and unmatched Square sales, with matching amounts first" do
        card = create(:payment_method, :active, user: @member.user, display_brand: "visa", last_four: "4242")
        create(:payment_method, :detached, user: @member.user, last_four: "9999")
        create(:payment_method, :active, last_four: "8888")
        stub_square_sales(square_payment(id: "other", amount: 500), square_payment(id: "match", amount: 1350))

        get new_admin_member_payment_url(@member)

        assert_response :success
        assert_select "#card-charge option", 1
        assert_select "#card-charge option[value='#{card.id}']", /Visa 4242/
        assert_select "#card-charge input[name='admin_card_charge[amount_dollars]'][value='13.50']"
        assert_equal %w[square-sale-match square-sale-other], css_select(".square-sales tbody tr").pluck("id")
        assert_select "#square-sale-match .label", "matches what's owed"
      end

      test "still lets staff record by hand when Square is down" do
        stub_square_failure

        get new_admin_member_payment_url(@member)

        assert_response :success
        assert_select "p", /couldn't load sales from Square/
        assert_select "#manual-payment"
      end

      test "records a cash payment to the cent" do
        post admin_member_payments_url(@member), params: {admin_payment: {amount_dollars: "13.50", payment_source: "cash"}}

        assert_redirected_to admin_member_url(@member)
        assert_equal Money.new(0), @member.account_balance
      end

      test "won't record a Stripe payment by hand" do
        stub_square_sales

        assert_no_difference "Adjustment.count" do
          post admin_member_payments_url(@member), params: {admin_payment: {amount_dollars: "13", payment_source: "stripe"}}
        end
        assert_response :unprocessable_content
      end
    end
  end
end
