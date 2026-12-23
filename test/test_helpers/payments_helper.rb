require "webmock/minitest"

# Fakes Stripe and Square at the HTTP level, so the real clients build the requests
module PaymentsHelper
  STRIPE_PAYMENT_INTENTS_URL = "https://api.stripe.com/v1/payment_intents"
  SQUARE_PAYMENTS_URL = "https://connect.squareupsandbox.com/v2/payments"

  def stub_stripe_charge(status: "succeeded", id: "pi_123", amount: 1000)
    stub_request(:post, STRIPE_PAYMENT_INTENTS_URL)
      .to_return_json(status: 200, body: {id: id, object: "payment_intent", status: status, amount: amount, currency: "usd"})
  end

  def stub_stripe_decline
    stub_request(:post, STRIPE_PAYMENT_INTENTS_URL)
      .to_return_json(status: 402, body: {error: {type: "card_error", code: "card_declined", message: "Your card was declined."}})
  end

  def square_payment(id: "sale_1", amount: 1000, **attributes)
    {
      id: id,
      order_id: "order_#{id}",
      status: "COMPLETED",
      location_id: ENV.fetch("SQUARE_LOCATION_ID"),
      created_at: 10.minutes.ago.utc.iso8601,
      amount_money: {amount: amount, currency: "USD"},
      source_type: "CARD",
      card_details: {card: {card_brand: "VISA", last_4: "1111"}}
    }.merge(attributes)
  end

  def stub_square_sales(*payments)
    stub_request(:get, SQUARE_PAYMENTS_URL).with(query: hash_including({}))
      .to_return_json(status: 200, body: payments.any? ? {payments: payments} : {})
  end

  def stub_square_sale(payment)
    stub_request(:get, "#{SQUARE_PAYMENTS_URL}/#{payment[:id]}").to_return_json(status: 200, body: {payment: payment})
  end

  def stub_square_failure
    stub_request(:get, /#{Regexp.escape(SQUARE_PAYMENTS_URL)}/o)
      .to_return_json(status: 401, body: {errors: [{category: "AUTHENTICATION_ERROR", code: "UNAUTHORIZED"}]})
  end
end
