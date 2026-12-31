# A ReservationHold represents a hold on a quantity of an ItemPool for its reservation's dates.
class ReservationHold < ApplicationRecord
  belongs_to :reservation
  belongs_to :item_pool
  has_many :reservation_loans

  # Always the reservation's dates, so they follow it when they change
  delegate :started_at, :ended_at, to: :reservation

  validates :quantity, numericality: {only_integer: true, greater_than: 0}
  validate :ensure_quantity_is_available
  validate :ensure_quantity_covers_existing_loans
  validate :ensure_quantity_is_within_item_limits, if: :adding_items?, unless: :staff_updating

  # TODO add database constraint
  validates :item_pool_id, uniqueness: {scope: :reservation_id, message: "already added to this reservation"}

  acts_as_tenant :library

  # Staff set this so a hold can go over the item limits that members are held to
  attr_accessor :staff_updating

  # Total number of items that were reserved
  def loaned_quantity
    reservation_loans.sum(:quantity)
  end

  # Do all held items have an associated loaned item?
  def satisfied?
    loaned_quantity == quantity
  end

  # How many more items are needed to satisfy this hold?
  def remaining_quantity
    quantity - loaned_quantity
  end

  def uniquely_numbered?
    item_pool.uniquely_numbered?
  end

  # Total usage fee for all of the held items
  def usage_fee
    item_pool.usage_fee_for(started_at, ended_at) * quantity
  end

  private

  def ensure_quantity_is_available
    return if reservation.nil? || item_pool.nil? || started_at.nil? || ended_at.nil?

    max_available = item_pool.max_available_between(started_at, ended_at, ignored_reservation_id: reservation_id)
    unless quantity <= max_available
      message = (max_available == 0) ? "none available" : "only #{max_available} available for this reservation"
      errors.add(:quantity, message)
    end
  end

  def ensure_quantity_is_within_item_limits
    return if reservation.nil? || item_pool.nil?

    maximum = ReservationItemLimits.new(reservation).maximum_for(item_pool)
    unless quantity <= maximum
      errors.add(:quantity, maximum.zero? ? "is over the limit for this reservation" : "can be at most #{maximum}")
    end
  end

  # Only check the item limits when items are being added, so a reservation that's already over a
  # limit (because staff went over it, or the limit was lowered) can still have items removed
  def adding_items?
    new_record? || item_pool_id_changed? || (quantity_changed? && quantity.to_i > quantity_was.to_i)
  end

  def ensure_quantity_covers_existing_loans
    required_by_loans = loaned_quantity
    if quantity < required_by_loans
      message = "#{required_by_loans} are required by existing loans"
      errors.add(:quantity, message)
    end
  end
end
