class ItemPool < ApplicationRecord
  include ItemCategorization
  include ReservableNumbering

  has_rich_text :description
  has_one_attached :image

  belongs_to :creator, class_name: "User"
  belongs_to :reservation_policy, optional: true
  has_many :reservable_items
  has_many :reservation_holds

  before_validation :assign_number

  validates :name, presence: true
  validates :number, numericality: {only_integer: true, allow_nil: true}, uniqueness: {scope: :library, allow_nil: true}
  validates :number, presence: true, unless: :uniquely_numbered
  validate :unnumbered_has_no_items
  validates :periodic_fee_period, numericality: {only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 365}

  monetize :usage_fee_cents, numericality: {greater_than_or_equal_to: 0}
  monetize :periodic_fee_cents, numericality: {greater_than_or_equal_to: 0}

  scope :uniquely_numbered, -> { where(uniquely_numbered: true) }
  scope :not_uniquely_numbered, -> { where(uniquely_numbered: false) }

  acts_as_tenant :library

  # Return how many total items are available for borrowing
  def max_reservable_quantity
    uniquely_numbered ? lendable_item_count : unnumbered_count
  end

  # How many items are in this pool, whatever their status
  def item_count
    uniquely_numbered ? reservable_items_count : unnumbered_count
  end

  # How many of this pool's numbered items can be lent out. Only active items can be; ones that are
  # pending, in maintenance, missing, or retired aren't counted. Uses the loaded items when they've
  # been preloaded, to avoid a query per pool.
  def lendable_item_count
    if association(:reservable_items).loaded?
      reservable_items.count(&:active?)
    else
      reservable_items.active.count
    end
  end

  # For each day from starts to ends: how many items are available, how many are out on
  # reservations, and how many are in their buffer days after a return.
  # Returns date => {available:, reserved:, buffer:}. Holds on the ignored reservation aren't
  # counted.
  def availability_by_date(starts, ends, ignored_reservation_id: nil)
    total_items = max_reservable_quantity
    totals_by_day = self.class.reserved_by_day(starts, ends, ignored_reservation_id:)
      .where(item_pools: {id: id})
      .group("the_day")
      .pluck(
        "the_day",
        Arel.sql("COALESCE(SUM(reservation_holds.quantity) FILTER (WHERE the_day <= reservations.ended_at), 0)"),
        Arel.sql("COALESCE(SUM(reservation_holds.quantity) FILTER (WHERE the_day > reservations.ended_at), 0)")
      )
      .to_h { |day, reserved, buffer| [day.to_date, [reserved, buffer]] }

    starts.to_date.upto(ends.to_date).each_with_object({}) do |date, hash|
      reserved, buffer = totals_by_day.fetch(date, [0, 0])
      hash[date] = {available: [total_items - reserved - buffer, 0].max, reserved:, buffer:}
    end
  end

  # Return a Hash of date => how many items aren't reserved on that day, for every day from
  # first_date to last_date
  def available_by_date(first_date, last_date)
    availability_by_date(first_date.beginning_of_day, last_date.end_of_day).transform_values { |day| day[:available] }
  end

  # Return the maximum number of items that are available for reservation for the entire duration
  # between starts and ends, never less than 0. Items also have to be free for the buffer days after
  # ends, while they're washed and inspected.
  def max_available_between(starts, ends, ignored_reservation_id: nil)
    availability_by_date(starts, ends + buffer_days.days, ignored_reservation_id:).values.pluck(:available).min || max_reservable_quantity
  end

  def max_reservable_for_reservation(reservation)
    max_available_between(reservation.started_at, reservation.ended_at, ignored_reservation_id: reservation.id)
  end

  def available_for_reservation?(reservation)
    max_reservable_for_reservation(reservation) > 0
  end

  # The ids of item pools that are available_for_reservation?, worked out for every pool at once.
  # Each pool's buffer days after the reservation have to be free too, so the days are counted up to
  # the longest buffer, and then up to each pool's own buffer.
  def self.ids_available_for_reservation(reservation)
    most_reserved = Hash.new(0)
    longest_buffer = [ReservationPolicy.maximum(:buffer_days).to_i, ReservationPolicy.default_policy.buffer_days].max
    reserved_by_day(reservation.started_at, reservation.ended_at + longest_buffer.days, ignored_reservation_id: reservation.id)
      .where(sanitize_sql_array(["the_day <= ?::timestamp + make_interval(days => #{buffer_days_sql})", reservation.ended_at]))
      .group("item_pools.id", "the_day")
      .pluck("item_pools.id", Arel.sql("COALESCE(SUM(reservation_holds.quantity), 0)"))
      .each { |id, reserved| most_reserved[id] = [most_reserved[id], reserved].max }

    all.includes(:reservable_items).select { |item_pool| item_pool.max_reservable_quantity - most_reserved[item_pool.id] > 0 }.map(&:id)
  end

  # Reservation holds for each day between starts and ends, for grouping and summing. A reservation
  # holds its items from pickup until the end of its pool's buffer days after dropoff, since they
  # can't go out again until they've been washed and inspected. Holds on the ignored reservation,
  # and on reservations that don't hold items (pending and cancelled ones), aren't included.
  def self.reserved_by_day(starts, ends, ignored_reservation_id: nil)
    query = joins(reservation_holds: :reservation)
      .left_joins(:reservation_policy)
      .joins(sanitize_sql_array(["JOIN generate_series(?, ?, interval '1 day') d(the_day) ON the_day BETWEEN reservations.started_at AND reservations.ended_at + make_interval(days => #{buffer_days_sql})", starts, ends]))
      .where.not(reservations: {status: Reservation::STATUSES_NOT_HOLDING_ITEMS})
    query = query.where.not(reservations: {id: ignored_reservation_id}) if ignored_reservation_id
    query
  end

  # SQL for the buffer days of each item pool's reservation policy, using the default policy's for
  # pools without one
  def self.buffer_days_sql
    sanitize_sql_array(["COALESCE(reservation_policies.buffer_days, ?)", ReservationPolicy.default_policy.buffer_days])
  end

  # How many days after a reservation ends before this pool's items can go out again
  def buffer_days
    (reservation_policy || ReservationPolicy.default_policy).buffer_days
  end

  def usage_fee?
    usage_fee.positive? || periodic_fee.positive?
  end

  # Return the fee for using one item from this pool between starts and ends. The usage fee is charged once,
  # and the periodic fee is charged for every started period, with a minimum of one period.
  #
  # Time is measured from the end of the first day to the end of the last day, so a Monday to Monday
  # reservation is 7 days. That's the number of calendar days between the two dates, which (unlike
  # subtracting times) isn't thrown off by daylight saving time changes.
  def usage_fee_for(starts, ends)
    days = (ends.to_date - starts.to_date).to_i
    periods = (days / periodic_fee_period.to_f).ceil
    usage_fee + periodic_fee * [periods, 1].max
  end

  def usage_fee_for_reservation(reservation)
    usage_fee_for(reservation.started_at, reservation.ended_at)
  end

  private

  def assign_number
    if !uniquely_numbered && number.blank?
      self.number = self.class.next_reservable_number
    end
  end

  def unnumbered_has_no_items
    if !uniquely_numbered && reservable_items.size > 0
      errors.add(:uniquely_numbered, "must be uniquely numbered with attached reservable items")
    end
  end
end
