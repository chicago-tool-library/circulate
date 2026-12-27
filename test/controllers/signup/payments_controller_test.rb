require "test_helper"

module Signup
  class PaymentsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers
    include SquareHelper

    setup do
      create(:agreement_document)
      post signup_members_url, params: {
        member_signup_form: attributes_for(:member, password: "password", password_confirmation: "password")
      }
      assert_redirected_to signup_agreement_url
      @member = Member.find(session[:member_id])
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
          return_to: "http://example.com/signup/payments/callback",
          member_id: @member.id,
          date: Date.current)

        SquareCheckout.stub :new, mock_checkout do
          post signup_payments_url, params: {membership_payment_form: {amount_dollars: "12"}}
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
        post signup_payments_url, params: {membership_payment_form: {amount_dollars: "12"}}
      end

      assert_redirected_to "http://example.com/signup/payments/new"
      follow_redirect!

      assert_select ".toast-error", /There was a problem connecting to our payment processor/

      assert_mock mock_result
      assert_mock mock_checkout
    end

    test "skip creates a pending membership so staff can complete it in person" do
      assert_difference "Membership.count" => 1 do
        post skip_signup_payments_url
      end
      assert_redirected_to signup_confirmation_url

      membership = @member.reload.pending_membership
      assert membership
      assert_equal "initial", membership.membership_type
    end

    test "skip does not create a second pending membership" do
      create(:pending_membership, member: @member)
      assert_no_difference "Membership.count" do
        post skip_signup_payments_url
      end
      assert_redirected_to signup_confirmation_url
    end

    test "successful callback invocation" do
      mock_result = Minitest::Mock.new
      mock_result.expect :success?, true
      mock_result.expect :value, Money.new(1234)

      mock_checkout = Minitest::Mock.new
      mock_checkout.expect(:fetch_order, mock_result, order_id: "abcd1234", member_id: @member.id)

      SquareCheckout.stub :new, mock_checkout do
        assert_difference "Membership.count" => 1, "Adjustment.count" => 2 do
          get callback_signup_payments_url, params: {orderId: "abcd1234"}
        end
      end

      assert_redirected_to signup_confirmation_url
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
          get callback_signup_payments_url, params: {orderId: "abcd1234"}
        end
      end

      assert_redirected_to "http://example.com/signup/confirmation"

      follow_redirect!
      assert_select ".toast-error", /There was an error processing your payment/

      assert_mock mock_result
      assert_mock mock_checkout
    end

    test "failed callback invocation by timing out the session" do
      mock_result = Minitest::Mock.new
      mock_result.expect :success?, false
      mock_result.expect :error, [{code: "ERROR_CODE"}]

      travel_to(session[:timeout] + 1.minute) do
        get callback_signup_payments_url, params: {orderId: "abcd1234"}
      end

      assert_redirected_to "http://example.com/signup"

      follow_redirect!
      assert_select ".toast-error", text: "Your session expired. Please come into the library to complete signup."
    end

    test "failed callback invocation by not finding a transaction" do
      mock_result = Minitest::Mock.new
      mock_result.expect :success?, false
      mock_result.expect :error, [{code: "NOT_FOUND"}]

      mock_checkout = Minitest::Mock.new
      mock_checkout.expect :fetch_order, mock_result, order_id: String, member_id: Integer

      SquareCheckout.stub :new, mock_checkout do
        assert_no_difference ["Membership.count", "Adjustment.count"] do
          get callback_signup_payments_url, params: {orderId: "abcd1234"}
        end
      end

      assert_equal 200, response.status

      assert_equal @member.id, session[:member_id]
      assert_equal 1, session[:attempts]

      assert_mock mock_result
      assert_mock mock_checkout
    end

    test "failed callback invocation by not finding an order 10 times" do
      11.times do |i|
        mock_result = Minitest::Mock.new
        mock_result.expect :success?, false
        mock_result.expect :error, [{code: "NOT_FOUND"}]

        mock_checkout = Minitest::Mock.new
        mock_checkout.expect :fetch_order, mock_result, order_id: String, member_id: Integer

        SquareCheckout.stub :new, mock_checkout do
          get callback_signup_payments_url, params: {orderId: "abcd1234"}
        end

        assert_mock mock_result
        assert_mock mock_checkout

        if i < 10
          assert_equal 200, response.status
          assert_equal i + 1, session[:attempts]
        else
          assert_redirected_to "http://example.com/signup/confirmation"
          assert_match(/There was an error processing your payment/, flash[:error])
          refute session[:attempts]
        end
      end
    end

    test "someone else's payment doesn't count" do
      stub_square_orders("order-1" => square_order(create(:member))) do
        assert_no_difference ["Membership.count", "Adjustment.count"] do
          get callback_signup_payments_url, params: {orderId: "order-1"}
        end
      end

      assert_redirected_to signup_confirmation_url
      assert_match(/There was an error processing your payment/, flash[:error])
    end

    test "a payment that wasn't for a membership doesn't count" do
      stub_square_orders("order-1" => square_order(@member).except(:reference_id)) do
        assert_no_difference ["Membership.count", "Adjustment.count"] do
          get callback_signup_payments_url, params: {orderId: "order-1"}
        end
      end

      assert_redirected_to signup_confirmation_url
      assert_match(/There was an error processing your payment/, flash[:error])
    end

    test "a payment only counts once when Square's redirect arrives twice" do
      Membership.create_for_member(@member, amount: Money.new(4200), source: "square", square_transaction_id: "order-1")

      stub_square_orders("order-1" => square_order(@member)) do
        assert_no_enqueued_emails do
          assert_no_difference ["Membership.count", "Adjustment.count"] do
            get callback_signup_payments_url, params: {orderId: "order-1"}
          end
        end
      end

      assert_redirected_to signup_confirmation_url
      assert_nil flash[:error]
      assert_equal 4200, session[:amount]
    end

    test "records the payment once Square can find the order" do
      stub_square_orders({}) do
        2.times do
          get callback_signup_payments_url, params: {orderId: "order-1"}
          assert_response :success
        end
      end

      stub_square_orders("order-1" => square_order(@member)) do
        assert_difference "Membership.count" => 1, "Adjustment.count" => 2 do
          get callback_signup_payments_url, params: {orderId: "order-1"}
        end
      end

      assert_redirected_to signup_confirmation_url
      assert_equal Money.new(4200), @member.reload.pending_membership.amount
    end
  end
end
