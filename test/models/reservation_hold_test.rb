require "test_helper"

class ReservationHoldTest < ActiveSupport::TestCase
  test "prevents deletion with a dependent reservation hold" do
    reservable_item = create(:reservable_item)
    reservation_hold = create(:reservation_hold, item_pool: reservable_item.item_pool)

    assert_equal reservation_hold.quantity, 1

    create(:reservation_loan, reservation: reservation_hold.reservation, reservation_hold:, reservable_item:)

    assert_raises ActiveRecord::InvalidForeignKey do
      reservation_hold.destroy
    end
  end

  test "prevents reducing quantity beyond what is relied on by loans" do
    reservable_items = [create(:reservable_item)]
    reservable_items += 4.times.map do
      create(:reservable_item, item_pool: reservable_items.first.item_pool)
    end
    reservation_hold = create(:reservation_hold, item_pool: reservable_items.first.item_pool, quantity: 4)

    assert_equal reservation_hold.quantity, 4

    3.times do |i|
      create(:reservation_loan,
        reservation: reservation_hold.reservation,
        reservable_item: reservable_items[i],
        reservation_hold:)
    end

    reservation_hold.quantity = 2
    refute reservation_hold.valid?
    assert_equal reservation_hold.errors[:quantity], ["3 are required by existing loans"]
  end

  test "prevents reducing quantity beyond what is relied on by loans on unnumbered items" do
    item_pool = create(:item_pool, :unnumbered, unnumbered_count: 5)
    reservation_hold = create(:reservation_hold, item_pool: item_pool, quantity: 4)

    assert_equal reservation_hold.quantity, 4

    create(:reservation_loan,
      reservation: reservation_hold.reservation,
      quantity: 3,
      reservation_hold:)

    reservation_hold.quantity = 2
    refute reservation_hold.valid?
    assert_equal reservation_hold.errors[:quantity], ["3 are required by existing loans"]
  end

  test "usage_fee charges the item pool's fee for each held item" do
    item_pool = build(:item_pool, usage_fee: 10, periodic_fee: 2)
    reservation = build(:reservation, started_at: Time.zone.parse("2026-10-02 00:00"), ended_at: Time.zone.parse("2026-10-05 00:00"))
    reservation_hold = build(:reservation_hold, reservation:, item_pool:, quantity: 3)

    assert_equal Money.new(48_00), reservation_hold.usage_fee
  end

  test "usage_fee is zero when the item pool has no fee" do
    reservation = build(:reservation, started_at: Time.zone.parse("2026-10-02 00:00"), ended_at: Time.zone.parse("2026-10-05 00:00"))
    reservation_hold = build(:reservation_hold, reservation:, quantity: 2)

    assert_equal Money.new(0), reservation_hold.usage_fee
  end

  test "can't go over the item limit on its reservation policy" do
    tents = create(:reservation_policy, name: "Tents", maximum_items_per_reservation: 2)
    pool = create(:item_pool, :unnumbered, unnumbered_count: 5, reservation_policy: tents)
    other_pool = create(:item_pool, :unnumbered, unnumbered_count: 5, reservation_policy: tents)
    reservation = create(:reservation)
    create(:reservation_hold, reservation:, item_pool: pool, quantity: 2)

    hold = build(:reservation_hold, reservation:, item_pool: other_pool, quantity: 1)
    refute hold.valid?
    assert_equal ["is over the limit for this reservation"], hold.errors[:quantity]
  end

  test "can't increase its quantity past the item limit" do
    tents = create(:reservation_policy, name: "Tents", maximum_items_per_reservation: 2)
    pool = create(:item_pool, :unnumbered, unnumbered_count: 5, reservation_policy: tents)
    hold = create(:reservation_hold, item_pool: pool, quantity: 1)

    hold.quantity = 3
    refute hold.valid?
    assert_equal ["can be at most 2"], hold.errors[:quantity]

    hold.quantity = 2
    assert hold.valid?
  end

  test "can't go over the total items limit" do
    pool = create(:item_pool, :unnumbered, unnumbered_count: 50)
    hold = build(:reservation_hold, item_pool: pool, quantity: ReservationItemLimits::MAXIMUM_ITEMS + 1)

    refute hold.valid?
    assert_equal ["can be at most 30"], hold.errors[:quantity]
  end

  test "can reduce its quantity when the reservation is over an item limit" do
    tents = create(:reservation_policy, maximum_items_per_reservation: 2)
    pool = create(:item_pool, :unnumbered, unnumbered_count: 5, reservation_policy: tents)
    hold = create(:reservation_hold, item_pool: pool, quantity: 4, staff_updating: true)

    hold = ReservationHold.find(hold.id)
    hold.quantity = 3
    assert hold.valid?
  end

  test "staff can go over the item limits" do
    tents = create(:reservation_policy, maximum_items_per_reservation: 2)
    pool = create(:item_pool, :unnumbered, unnumbered_count: 5, reservation_policy: tents)
    hold = build(:reservation_hold, reservation: create(:reservation), item_pool: pool, quantity: 3)
    refute hold.valid?
    assert_equal ["can be at most 2"], hold.errors[:quantity]

    hold.staff_updating = true
    assert hold.valid?
  end
end
