require "test_helper"

class ReservationItemLimitsTest < ActiveSupport::TestCase
  setup do
    @tents = create(:reservation_policy, name: "Tents", maximum_items_per_reservation: 2)
    @tent_pool = create(:item_pool, :unnumbered, unnumbered_count: 50, reservation_policy: @tents)
    @other_tent_pool = create(:item_pool, :unnumbered, unnumbered_count: 50, reservation_policy: @tents)
    @unlimited_pool = create(:item_pool, :unnumbered, unnumbered_count: 50, reservation_policy: create(:reservation_policy))
    @reservation = create(:reservation)
  end

  test "a policy's limit counts items from all of its item pools together" do
    create(:reservation_hold, reservation: @reservation, item_pool: @tent_pool, quantity: 1)
    limits = ReservationItemLimits.new(@reservation)

    assert_equal 2, limits.maximum_for(@tent_pool)
    assert_equal 1, limits.maximum_for(@other_tent_pool)
  end

  test "is never less than zero" do
    create(:reservation_hold, reservation: @reservation, item_pool: @tent_pool, quantity: 5, staff_updating: true)

    assert_equal 0, ReservationItemLimits.new(@reservation).maximum_for(@other_tent_pool)
  end

  test "limits the total items in a reservation" do
    create(:reservation_hold, reservation: @reservation, item_pool: @unlimited_pool, quantity: 29)
    limits = ReservationItemLimits.new(@reservation)

    assert_equal 1, limits.maximum_for(@tent_pool)
    assert_equal 30, limits.maximum_for(@unlimited_pool)
  end

  test "item pools without a policy use the default policy's limit" do
    default = create(:reservation_policy, default: true, maximum_items_per_reservation: 3)
    pool = create(:item_pool, :unnumbered, unnumbered_count: 50)
    another_pool = create(:item_pool, :unnumbered, unnumbered_count: 50, reservation_policy: default)
    create(:reservation_hold, reservation: @reservation, item_pool: pool, quantity: 2)

    assert_equal 1, ReservationItemLimits.new(@reservation).maximum_for(another_pool)
  end

  test "a new reservation can hold up to the limits" do
    limits = ReservationItemLimits.new(build(:reservation))

    assert_equal 2, limits.maximum_for(@tent_pool)
    assert_equal 30, limits.maximum_for(@unlimited_pool)
  end

  test "violations lists the limits a reservation is over" do
    create(:reservation_hold, reservation: @reservation, item_pool: @tent_pool, quantity: 2, staff_updating: true)
    create(:reservation_hold, reservation: @reservation, item_pool: @other_tent_pool, quantity: 1, staff_updating: true)
    create(:reservation_hold, reservation: @reservation, item_pool: @unlimited_pool, quantity: 30, staff_updating: true)

    violations = ReservationItemLimits.new(@reservation).violations

    assert_equal [
      ReservationItemLimits::Violation.new(policy: @tents, quantity: 3, maximum: 2),
      ReservationItemLimits::Violation.new(policy: nil, quantity: 33, maximum: 30)
    ], violations
  end

  test "violations is empty when the reservation is within its limits" do
    create(:reservation_hold, reservation: @reservation, item_pool: @tent_pool, quantity: 2)

    assert_empty ReservationItemLimits.new(@reservation).violations
  end
end
