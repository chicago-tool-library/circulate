require "test_helper"

class ItemPoolTest < ActiveSupport::TestCase
  setup do
    @starts = Time.zone.parse("2024-02-15").beginning_of_day
    @ends = Time.zone.parse("2024-02-22").end_of_day
  end

  test "unnumbered pools are assigned the next number after reservable items" do
    create(:reservable_item, number: 41)
    item_pool = create(:item_pool, :unnumbered)

    assert_equal 42, item_pool.number
  end

  test "uniquely numbered pools are not assigned a number" do
    item_pool = create(:item_pool)

    assert_nil item_pool.number
  end

  test "switching a pool to unnumbered assigns a number" do
    item_pool = create(:item_pool)
    item_pool.update!(uniquely_numbered: false, unnumbered_count: 3)

    assert item_pool.number.present?
  end

  test "a pool can't use a number used by a reservable item" do
    reservable_item = create(:reservable_item)
    item_pool = build(:item_pool, :unnumbered, number: reservable_item.number)

    refute item_pool.valid?
    assert_includes item_pool.errors[:number], "is already used by a reservable item"
  end

  test "a pool can't use a number used by another pool" do
    other_pool = create(:item_pool, :unnumbered)
    item_pool = build(:item_pool, :unnumbered, number: other_pool.number)

    refute item_pool.valid?
    assert_includes item_pool.errors[:number], "has already been taken"
  end

  test "max_reservable_percentage_points is calculated" do
    item_pool = create(:item_pool, max_reservable_percent: 0.7)

    assert_equal 70, item_pool.max_reservable_percentage_points
  end

  test "max_reservable_percentage_points= sets max_reservable_percent" do
    item_pool = create(:item_pool)
    item_pool.max_reservable_percentage_points = 56

    assert_equal 0.56, item_pool.max_reservable_percent
    assert item_pool.valid?
  end

  test "no items available with no reservable items" do
    item_pool = create(:item_pool)

    assert_equal 0, item_pool.max_available_between(@starts, @ends)
  end

  test "multiple items available with no reservations" do
    reservable_item = create(:reservable_item)
    2.times { create(:reservable_item, item_pool: reservable_item.item_pool) }

    assert_equal 3, reservable_item.item_pool.max_available_between(@starts, @ends)
  end

  test "handles reservations aligned with the query" do
    # reservation  |-------|
    # query        |-------|

    reservable_item = create(:reservable_item)
    item_pool = reservable_item.item_pool
    2.times { create(:reservable_item, item_pool: item_pool) }

    reservation = create(:reservation, :approved, started_at: @starts, ended_at: @ends)
    create(:reservation_hold, reservation: reservation, item_pool: item_pool, quantity: 1)

    assert_equal 2, reservable_item.item_pool.max_available_between(@starts, @ends)
  end

  test "handles multiple reservations that don't overlap" do
    # reservation 1  |-------|
    # reservation 2            |-------|
    # query               |-------|

    reservable_item = create(:reservable_item)
    item_pool = reservable_item.item_pool
    2.times { create(:reservable_item, item_pool: item_pool) }

    reservation1 = create(:reservation, :approved, started_at: @starts - 4.days, ended_at: @ends - 4.days)
    create(:reservation_hold, reservation: reservation1, item_pool: item_pool, quantity: 1)

    reservation2 = create(:reservation, :approved, started_at: @starts + 4.days, ended_at: @ends + 4.days)
    create(:reservation_hold, reservation: reservation2, item_pool: item_pool, quantity: 1)

    assert_equal 2, reservable_item.item_pool.max_available_between(@starts, @ends)
  end

  test "handles overlapping reservations" do
    # reservation 1  |-------|
    # reservation 2      |-------|
    # query            |-------|

    reservable_item = create(:reservable_item)
    item_pool = reservable_item.item_pool
    2.times { create(:reservable_item, item_pool: item_pool) }

    reservation1 = create(:reservation, :approved, started_at: @starts - 2.days, ended_at: @ends - 2.days)
    create(:reservation_hold, reservation: reservation1, item_pool: item_pool, quantity: 1)

    reservation2 = create(:reservation, :approved, started_at: @starts + 2.days, ended_at: @ends + 2.days)
    create(:reservation_hold, reservation: reservation2, item_pool: item_pool, quantity: 1)

    assert_equal 1, reservable_item.item_pool.max_available_between(@starts, @ends)
  end

  test "handles multiple reservations within query bounds" do
    # reservation 1   |-|
    # reservation 2      |-|
    # reservation 3         |-|
    # query          |----------|

    reservable_item = create(:reservable_item)
    item_pool = reservable_item.item_pool
    2.times { create(:reservable_item, item_pool: item_pool) }

    reservation1 = create(:reservation, :approved, started_at: @starts, ended_at: @starts.end_of_day + 2.days)
    create(:reservation_hold, reservation: reservation1, item_pool: item_pool, quantity: 1)

    reservation2 = create(:reservation, :approved, started_at: @starts + 3.days, ended_at: @starts.end_of_day + 4.days)
    create(:reservation_hold, reservation: reservation2, item_pool: item_pool, quantity: 1)

    reservation3 = create(:reservation, :approved, started_at: @starts + 5.days, ended_at: @starts.end_of_day + 6.days)
    create(:reservation_hold, reservation: reservation3, item_pool: item_pool, quantity: 1)

    assert_equal 2, reservable_item.item_pool.max_available_between(@starts, @ends)
  end

  test "handles multiple overlapping reservations within query bounds" do
    # reservation 1   |----|
    # reservation 2      |-|
    # reservation 3         |-|
    # query          |----------|

    reservable_item = create(:reservable_item)
    item_pool = reservable_item.item_pool
    2.times { create(:reservable_item, item_pool: item_pool) }

    reservation1 = create(:reservation, :approved, started_at: @starts, ended_at: @starts.end_of_day + 4.days)
    create(:reservation_hold, reservation: reservation1, item_pool: item_pool, quantity: 1)

    reservation2 = create(:reservation, :approved, started_at: @starts + 3.days, ended_at: @starts.end_of_day + 4.days)
    create(:reservation_hold, reservation: reservation2, item_pool: item_pool, quantity: 1)

    reservation3 = create(:reservation, :approved, started_at: @starts + 5.days, ended_at: @starts.end_of_day + 6.days)
    create(:reservation_hold, reservation: reservation3, item_pool: item_pool, quantity: 1)

    assert_equal 1, reservable_item.item_pool.max_available_between(@starts, @ends)
  end

  test "limits how many items can be on a reservation using max_reservable_percent" do
    item_pool = create(:item_pool, max_reservable_percent: 0.5)
    8.times { create(:reservable_item, item_pool: item_pool) }

    assert_equal 4, item_pool.max_reservable_quantity(per_reservation: true)

    # make sure we're rounding down
    item_pool.reservable_items.last.destroy!
    assert_equal 3, item_pool.max_reservable_quantity(per_reservation: true)
  end

  test "defaults to no usage fee" do
    item_pool = build(:item_pool)

    assert_equal Money.new(0), item_pool.usage_fee
    assert_equal Money.new(0), item_pool.periodic_fee
    assert_equal 1, item_pool.periodic_fee_period
    refute item_pool.usage_fee?
  end

  test "validates fees are not negative" do
    item_pool = build(:item_pool, usage_fee: -1, periodic_fee: -1)

    refute item_pool.valid?
    assert item_pool.errors.of_kind?(:usage_fee, :greater_than_or_equal_to)
    assert item_pool.errors.of_kind?(:periodic_fee, :greater_than_or_equal_to)
  end

  test "validates the periodic fee period" do
    refute build(:item_pool, periodic_fee_period: 0).valid?
    refute build(:item_pool, periodic_fee_period: 1.5).valid?
    refute build(:item_pool, periodic_fee_period: 366).valid?
    assert build(:item_pool, periodic_fee_period: 7).valid?
  end

  test "usage_fee_for charges the usage fee once" do
    item_pool = build(:item_pool, usage_fee: 10)

    assert_equal Money.new(10_00), item_pool.usage_fee_for(@starts, @starts + 1.day)
    assert_equal Money.new(10_00), item_pool.usage_fee_for(@starts, @starts + 30.days)
  end

  test "usage_fee_for charges the periodic fee for each started period" do
    item_pool = build(:item_pool, periodic_fee: 2)

    assert_equal Money.new(2_00), item_pool.usage_fee_for(@starts, @starts + 1.day)
    assert_equal Money.new(6_00), item_pool.usage_fee_for(@starts, @starts + 3.days)
    assert_equal Money.new(6_00), item_pool.usage_fee_for(@starts, @starts + 3.days + 1.hour), "only the dates matter"
  end

  test "usage_fee_for counts from the end of the first day to the end of the last day" do
    item_pool = build(:item_pool, periodic_fee: 2)
    monday = Time.zone.parse("2026-12-07")
    next_monday = Time.zone.parse("2026-12-14")

    assert_equal Money.new(14_00), item_pool.usage_fee_for(monday.beginning_of_day, next_monday.end_of_day)

    weekly = build(:item_pool, periodic_fee: 10, periodic_fee_period: 7)
    assert_equal Money.new(10_00), weekly.usage_fee_for(monday.beginning_of_day, next_monday.end_of_day)
  end

  test "usage_fee_for isn't affected by daylight saving time" do
    item_pool = build(:item_pool, periodic_fee: 10, periodic_fee_period: 7)

    Time.use_zone("America/Chicago") do
      # Clocks fall back on Sunday, November 1, 2026
      starts = Time.zone.parse("2026-10-29").beginning_of_day
      ends = Time.zone.parse("2026-11-05").end_of_day

      assert_equal Money.new(10_00), item_pool.usage_fee_for(starts, ends)
    end
  end

  test "usage_fee_for charges at least one period" do
    item_pool = build(:item_pool, periodic_fee: 2)

    assert_equal Money.new(2_00), item_pool.usage_fee_for(@starts, @starts + 2.hours)
    assert_equal Money.new(2_00), item_pool.usage_fee_for(@starts, @starts)
  end

  test "usage_fee_for uses the periodic fee period" do
    item_pool = build(:item_pool, periodic_fee: 5, periodic_fee_period: 7)

    assert_equal Money.new(5_00), item_pool.usage_fee_for(@starts, @starts + 7.days)
    assert_equal Money.new(10_00), item_pool.usage_fee_for(@starts, @starts + 8.days)
  end

  test "usage_fee_for combines the usage fee and periodic fee" do
    item_pool = build(:item_pool, usage_fee: 10, periodic_fee: 2)

    assert_equal Money.new(16_00), item_pool.usage_fee_for(@starts, @starts + 3.days)
  end

  test "usage_fee_for_reservation uses the reservation dates" do
    item_pool = build(:item_pool, usage_fee: 10, periodic_fee: 2)
    reservation = build(:reservation,
      started_at: Time.zone.parse("2026-10-02 00:00"),
      ended_at: Time.zone.parse("2026-10-04 12:00"))
    reservation.valid? # moves ended_at to the end of the day

    # October 2 to October 4 is 2 days
    assert_equal Money.new(14_00), item_pool.usage_fee_for_reservation(reservation)
  end

  test "available_by_date counts the items that aren't reserved each day" do
    travel_to Time.zone.parse("2026-12-09 12:00") do
      item_pool = create(:item_pool)
      create_list(:reservable_item, 2, item_pool:)
      # Picked up December 9 and returned December 16
      create(:reservation_hold, item_pool:, reservation: create(:reservation, :approved), quantity: 1)

      available = item_pool.available_by_date(Date.new(2026, 12, 8), Date.new(2026, 12, 17))

      assert_equal 2, available[Date.new(2026, 12, 8)]
      assert_equal 1, available[Date.new(2026, 12, 9)]
      assert_equal 1, available[Date.new(2026, 12, 16)]
      assert_equal 2, available[Date.new(2026, 12, 17)]
    end
  end

  test "ids_available_for_reservation matches available_for_reservation?" do
    reservation = create(:reservation)
    other_reservation = create(:reservation, :approved)
    later_reservation = create(:reservation, :approved, started_at: 3.weeks.from_now, ended_at: 4.weeks.from_now)

    free = create(:item_pool, name: "free")
    create_list(:reservable_item, 2, item_pool: free)

    fully_booked = create(:item_pool, name: "fully booked")
    create(:reservable_item, item_pool: fully_booked)
    create(:reservation_hold, reservation: other_reservation, item_pool: fully_booked)

    partly_booked = create(:item_pool, name: "partly booked")
    create_list(:reservable_item, 2, item_pool: partly_booked)
    create(:reservation_hold, reservation: other_reservation, item_pool: partly_booked)

    booked_later = create(:item_pool, name: "booked later")
    create(:reservable_item, item_pool: booked_later)
    create(:reservation_hold, reservation: later_reservation, item_pool: booked_later)

    held_by_this_reservation = create(:item_pool, name: "held by this reservation")
    create(:reservable_item, item_pool: held_by_this_reservation)
    create(:reservation_hold, reservation:, item_pool: held_by_this_reservation)

    unnumbered_booked = create(:item_pool, :unnumbered, name: "unnumbered booked", unnumbered_count: 3)
    create(:reservation_hold, reservation: other_reservation, item_pool: unnumbered_booked, quantity: 3)

    no_items = create(:item_pool, name: "no items")

    pools = [free, fully_booked, partly_booked, booked_later, held_by_this_reservation, unnumbered_booked, no_items]
    available_ids = ItemPool.ids_available_for_reservation(reservation)

    assert_equal [free, partly_booked, booked_later, held_by_this_reservation].map(&:name).sort,
      pools.select { |pool| available_ids.include?(pool.id) }.map(&:name).sort
    pools.each do |pool|
      assert_equal pool.available_for_reservation?(reservation), available_ids.include?(pool.id), pool.name
    end
  end

  test "only active items count toward what can be reserved" do
    item_pool = create(:item_pool)
    create_list(:reservable_item, 2, item_pool:)
    create(:reservable_item, item_pool:, status: "pending")
    create(:reservable_item, item_pool:, status: "maintenance")
    create(:reservable_item, item_pool:, status: "missing")
    create(:reservable_item, item_pool:, status: "retired", retired_reason: "broken")

    assert_equal 2, item_pool.reload.max_reservable_quantity
    assert_equal 2, ItemPool.includes(:reservable_items).find(item_pool.id).max_reservable_quantity, "with preloaded items"
    assert_equal 6, item_pool.item_count, "item_count includes every item"
  end

  test "items in maintenance can't be put on a reservation" do
    item_pool = create(:item_pool)
    create(:reservable_item, item_pool:)
    create(:reservable_item, item_pool:, status: "maintenance")
    reservation = create(:reservation)

    refute build(:reservation_hold, reservation:, item_pool:, quantity: 2).valid?
    assert build(:reservation_hold, reservation:, item_pool:, quantity: 1).valid?
  end

  test "a pool without active items isn't available" do
    reservation = create(:reservation)
    unavailable = %w[pending maintenance missing retired].map do |status|
      create(:item_pool, name: status).tap do |item_pool|
        create(:reservable_item, item_pool:, status:, retired_reason: ("broken" if status == "retired"))
      end
    end
    active = create(:item_pool, name: "active")
    create(:reservable_item, item_pool: active)

    available_ids = ItemPool.ids_available_for_reservation(reservation)

    assert_equal [active.id], available_ids & (unavailable + [active]).map(&:id)
    (unavailable + [active]).each do |pool|
      assert_equal pool.available_for_reservation?(reservation), available_ids.include?(pool.id), pool.name
    end
  end

  test "pending and cancelled reservations don't use up items" do
    reservation = create(:reservation)
    counted = {}
    Reservation.statuses.keys.each do |status|
      item_pool = create(:item_pool, name: status)
      create(:reservable_item, item_pool:)
      other_reservation = create(:reservation, status:)
      create(:reservation_hold, reservation: other_reservation, item_pool:)
      counted[status] = !item_pool.available_for_reservation?(reservation)
    end

    assert_equal %w[pending cancelled].sort, counted.reject { |_, used_up| used_up }.keys.sort
  end
end
