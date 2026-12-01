require "test_helper"

class ItemPoolsHelperTest < ActionView::TestCase
  test "names fee periods" do
    assert_equal "day", fee_period_name(1)
    assert_equal "week", fee_period_name(7)
    assert_equal "2 weeks", fee_period_name(14)
    assert_equal "10 days", fee_period_name(10)
  end

  test "describes a one-time fee" do
    assert_equal "$5.00 each time you borrow one", item_pool_fee_description(ItemPool.new(usage_fee: 5))
  end

  test "describes a periodic fee" do
    assert_equal "$2.00 per day for each one you borrow", item_pool_fee_description(ItemPool.new(periodic_fee: 2, periodic_fee_period: 1))
  end

  test "describes both fees" do
    item_pool = ItemPool.new(usage_fee: 5, periodic_fee: 10, periodic_fee_period: 7)

    assert_equal "$5.00 to borrow each one, plus $10.00 per week", item_pool_fee_description(item_pool)
  end

  test "describes nothing for a pool without fees" do
    assert_nil item_pool_fee_description(ItemPool.new)
  end

  test "explains how partial periods are charged" do
    assert_nil item_pool_fee_period_note(ItemPool.new(usage_fee: 5, periodic_fee_period: 7)), "no periodic fee"
    assert_nil item_pool_fee_period_note(ItemPool.new(periodic_fee: 2, periodic_fee_period: 1)), "daily"
    assert_equal "A partial week is charged as a full week.", item_pool_fee_period_note(ItemPool.new(periodic_fee: 2, periodic_fee_period: 7))
    assert_equal "Each 10-day period you start is charged in full.", item_pool_fee_period_note(ItemPool.new(periodic_fee: 2, periodic_fee_period: 10))
  end

  test "shows a zero reservation fee as free" do
    assert_equal "Free", reservation_fee_amount(Money.new(0))
    assert_equal "$12.50", reservation_fee_amount(Money.from_amount(12.50))
  end
end
