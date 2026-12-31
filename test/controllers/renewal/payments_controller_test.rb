require "test_helper"

module Renewal
  class PaymentsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers
    include SquareHelper

    setup do
      create(:agreement_document)
      @member = create(:verified_member)
      @membership = create(:membership, member: @member, started_at: 13.months.ago, ended_at: 1.month.ago)
      create(:adjustment,
        kind: Adjustment.kinds[:payment],
        payment_source: Adjustment.payment_sources[:square],
        amount: Money.new(50))
      create(:adjustment,
        adjustable: @membership,
        kind: Adjustment.kinds[:membership],
        amount: Money.new(-50))
      sign_in @member.user
    end

    test "creates a checkout_url" do
      mock_result = Minitest::Mock.new
      mock_result.expect :success?, true
      mock_result.expect :value, "https://squareup.com/checkout/12345"

      mock_checkout = Minitest::Mock.new
      Time.use_zone "America/Chicago" do
        mock_checkout.expect(:checkout_url, mock_result,
          amount: Money.new(1200),
          email: @member.email,
          return_to: "http://example.com/renewal/payments/callback",
          member_id: @member.id,
          date: Date.current)

        SquareCheckout.stub :new, mock_checkout do
          post renewal_payments_url, params: {membership_payment_form: {amount_dollars: "12"}}
        end

        assert_redirected_to "https://squareup.com/checkout/12345"

        assert_mock mock_result
        assert_mock mock_checkout
      end
    end

    test "fails to create a checkout_url" do
      mock_result = Minitest::Mock.new
      mock_result.expect :success?, false
      mock_result.expect :error, [{code: "SOMETHING_WENT_WRONG"}]

      mock_checkout = Minitest::Mock.new
      mock_checkout.expect(:checkout_url, mock_result,
        amount: Money,
        email: String,
        return_to: String,
        member_id: Integer,
        date: Date)

      SquareCheckout.stub :new, mock_checkout do
        post renewal_payments_url, params: {membership_payment_form: {amount_dollars: "12"}}
      end

      assert_redirected_to "http://example.com/renewal/payments/new"
      follow_redirect!

      assert_select ".toast-error", /There was a problem connecting to our payment processor/

      assert_mock mock_result
      assert_mock mock_checkout
    end

    test "skip creates a pending membership so the renewal banner clears" do
      assert_difference "Membership.count" => 1 do
        post skip_renewal_payments_url
      end

      assert_redirected_to renewal_confirmation_url
      assert @member.reload.pending_membership
    end

    test "skip does not create a second pending membership" do
      create(:pending_membership, member: @member)

      assert_no_difference "Membership.count" do
        post skip_renewal_payments_url
      end

      assert_redirected_to renewal_confirmation_url
    end

    test "successful callback invocation" do
      mock_result = Minitest::Mock.new
      mock_result.expect :success?, true
      mock_result.expect :value, Money.new(1234)

      mock_checkout = Minitest::Mock.new
      mock_checkout.expect(:fetch_order, mock_result,
        order_id: "abcd1234",
        member_id: @member.id)

      SquareCheckout.stub :new, mock_checkout do
        assert_difference "Membership.count" => 1, "Adjustment.count" => 2 do
          get callback_renewal_payments_url, params: {orderId: "abcd1234"}
        end
      end

      assert_redirected_to renewal_confirmation_url
      assert_equal 1234, session[:amount]
      refute session[:member_id]

      assert_mock mock_result
      assert_mock mock_checkout
    end

    test "failed callback invocation" do
      mock_result = Minitest::Mock.new
      mock_result.expect :success?, false
      mock_result.expect :error, [{code: "ERROR_CODE"}]

      mock_checkout = Minitest::Mock.new
      mock_checkout.expect :fetch_order, mock_result, order_id: String, member_id: Integer

      SquareCheckout.stub :new, mock_checkout do
        assert_no_difference ["Membership.count", "Adjustment.count"] do
          get callback_renewal_payments_url, params: {orderId: "abcd1234"}
        end
      end

      assert_redirected_to "http://example.com/renewal/confirmation"

      follow_redirect!
      assert_select ".toast-error", /There was an error processing your payment/

      assert_mock mock_result
      assert_mock mock_checkout
    end

    test "failed callback invocation by not finding a transaction" do
      mock_result = Minitest::Mock.new
      mock_result.expect :success?, false
      mock_result.expect :error, [{code: "NOT_FOUND"}]

      mock_checkout = Minitest::Mock.new
      mock_checkout.expect :fetch_order, mock_result, order_id: String, member_id: Integer

      SquareCheckout.stub :new, mock_checkout do
        assert_no_difference ["Membership.count", "Adjustment.count"] do
          get callback_renewal_payments_url, params: {orderId: "abcd1234"}
        end
      end

      assert_equal 200, response.status

      assert_equal 1, session[:attempts]

      assert_mock mock_result
      assert_mock mock_checkout
    end

    test "failed callback invocation by not finding a transaction 10 times" do
      11.times do |i|
        mock_result = Minitest::Mock.new
        mock_result.expect :success?, false
        mock_result.expect :error, [{code: "NOT_FOUND"}]

        mock_checkout = Minitest::Mock.new
        mock_checkout.expect :fetch_order, mock_result, order_id: String, member_id: Integer

        SquareCheckout.stub :new, mock_checkout do
          get callback_renewal_payments_url, params: {orderId: "abcd1234"}
        end

        assert_mock mock_result
        assert_mock mock_checkout

        if i < 10
          assert_equal 200, response.status
          assert_equal i + 1, session[:attempts]
        else
          assert_redirected_to "http://example.com/renewal/confirmation"
          assert_match(/There was an error processing your payment/, flash[:error])
          refute session[:attempts]
        end
      end
    end

    test "someone else's payment doesn't count" do
      stub_square_orders("order-1" => square_order(create(:member))) do
        assert_no_difference ["Membership.count", "Adjustment.count"] do
          get callback_renewal_payments_url, params: {orderId: "order-1"}
        end
      end

      assert_redirected_to renewal_confirmation_url
      assert_match(/There was an error processing your payment/, flash[:error])
    end

    test "a payment that wasn't for a membership doesn't count" do
      stub_square_orders("order-1" => square_order(@member).except(:reference_id)) do
        assert_no_difference ["Membership.count", "Adjustment.count"] do
          get callback_renewal_payments_url, params: {orderId: "order-1"}
        end
      end

      assert_redirected_to renewal_confirmation_url
      assert_match(/There was an error processing your payment/, flash[:error])
    end

    test "reloading after paying doesn't renew again" do
      stub_square_orders("order-1" => square_order(@member)) do
        assert_enqueued_emails 1 do
          assert_difference "Membership.count" => 1, "Adjustment.count" => 2 do
            2.times { get callback_renewal_payments_url, params: {orderId: "order-1"} }
          end
        end
      end

      assert_redirected_to renewal_confirmation_url
      assert_nil flash[:error]
      assert_equal 4200, session[:amount]
    end

    test "last year's payment doesn't pay for this year" do
      stub_square_orders("order-1" => square_order(@member), "order-2" => square_order(@member)) do
        get callback_renewal_payments_url, params: {orderId: "order-1"}

        travel_to 13.months.from_now do
          reset!
          sign_in @member.user
          assert_no_difference ["Membership.count", "Adjustment.count"] do
            get callback_renewal_payments_url, params: {orderId: "order-1"}
            assert_redirected_to renewal_confirmation_url
          end
          assert_difference "Membership.count" => 1, "Adjustment.count" => 2 do
            get callback_renewal_payments_url, params: {orderId: "order-2"}
          end
        end
      end
    end

    test "records the payment once Square can find the order" do
      stub_square_orders({}) do
        2.times do
          get callback_renewal_payments_url, params: {orderId: "order-1"}
          assert_response :success
        end
      end

      stub_square_orders("order-1" => square_order(@member)) do
        assert_difference "Membership.count" => 1, "Adjustment.count" => 2 do
          get callback_renewal_payments_url, params: {orderId: "order-1"}
        end
      end

      assert_redirected_to renewal_confirmation_url
      assert_equal Money.new(4200), @member.reload.active_membership.amount
    end
  end
end
