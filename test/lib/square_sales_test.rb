require "test_helper"
require "test_helpers/payments_helper"

class SquareSalesTest < ActiveSupport::TestCase
  include PaymentsHelper

  test "#unrecorded asks for this location's newest sales since the given time" do
    request = stub_square_sales

    result = SquareSales.build.unrecorded(since: Time.utc(2026, 12, 23, 18))

    assert_equal [], result.value
    assert_requested request.with(query: hash_including({
      begin_time: "2026-12-23T18:00:00Z", location_id: "SQLOCID1234", sort_order: "DESC", limit: "100"
    }))
  end

  test "#unrecorded describes card and cash sales" do
    stub_square_sales(
      square_payment(id: "card", amount: 1250),
      square_payment(id: "cash", source_type: "CASH", card_details: nil)
    )

    card, cash = SquareSales.build.unrecorded(since: 1.day.ago).value

    assert_equal ["card", Money.new(1250), "Visa 1111"], [card.id, card.amount, card.tender]
    assert_equal "Cash", cash.tender
  end

  test "#unrecorded leaves out sales that are unfinished, refunded, elsewhere or already recorded" do
    create(:square_payment_adjustment, square_payment_id: "recorded")
    create(:square_payment_adjustment, square_transaction_id: "online_order")
    stub_square_sales(
      square_payment(id: "good"),
      square_payment(id: "approved", status: "APPROVED"),
      square_payment(id: "refunded", refunded_money: {amount: 500, currency: "USD"}),
      square_payment(id: "elsewhere", location_id: "OTHER"),
      square_payment(id: "recorded"),
      square_payment(id: "online", order_id: "online_order")
    )

    assert_equal ["good"], SquareSales.build.unrecorded(since: 1.day.ago).value.map(&:id)
  end

  test "failures from Square and dropped connections are results, not exceptions" do
    stub_square_failure
    assert SquareSales.build.unrecorded(since: 1.day.ago).failure?
    assert SquareSales.build.find("sale_1").failure?

    stub_request(:get, /connect.squareupsandbox.com/).to_timeout
    assert SquareSales.build.unrecorded(since: 1.day.ago).failure?
  end

  test "#find refuses a sale that isn't completed" do
    stub_square_sale(square_payment(status: "CANCELED"))

    assert SquareSales.build.find("sale_1").failure?
  end
end
