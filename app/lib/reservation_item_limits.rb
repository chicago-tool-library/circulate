# Works out how many items a reservation can hold under the item limits: each reservation policy's
# maximum items per reservation, which counts every item from that policy's item pools together, and
# a limit on the total number of items in any reservation.
#
# Item pools without a reservation policy count against the default policy. Only saved holds are
# counted.
class ReservationItemLimits
  # The most items any one reservation can hold
  MAXIMUM_ITEMS = 30

  # A limit that a reservation holds more items than. policy is nil for the overall limit.
  Violation = Data.define(:policy, :quantity, :maximum)

  attr_reader :reservation, :default_policy

  def initialize(reservation, default_policy: ReservationPolicy.default_policy)
    @reservation = reservation
    @default_policy = default_policy
  end

  # The most items from item_pool that the reservation can hold, counting the ones it already holds
  def maximum_for(item_pool)
    other_holds = holds.reject { |hold| hold.item_pool_id == item_pool.id }
    room = MAXIMUM_ITEMS - other_holds.sum(&:quantity)

    policy = policy_for(item_pool)
    if policy.limit_items_per_reservation?
      in_policy = other_holds.select { |hold| policy_for(hold.item_pool) == policy }.sum(&:quantity)
      room = [room, policy.maximum_items_per_reservation - in_policy].min
    end

    [room, 0].max
  end

  # Which limits the reservation already holds more items than. This only happens when staff have
  # gone over them, or a policy's limit was lowered after the items were added.
  def violations
    violations = holds.group_by { |hold| policy_for(hold.item_pool) }.filter_map do |policy, policy_holds|
      quantity = policy_holds.sum(&:quantity)
      if policy.limit_items_per_reservation? && quantity > policy.maximum_items_per_reservation
        Violation.new(policy:, quantity:, maximum: policy.maximum_items_per_reservation)
      end
    end

    total = holds.sum(&:quantity)
    violations << Violation.new(policy: nil, quantity: total, maximum: MAXIMUM_ITEMS) if total > MAXIMUM_ITEMS
    violations
  end

  # The policy whose item limit applies to item_pool
  def policy_for(item_pool)
    item_pool.reservation_policy || default_policy
  end

  private

  def holds
    @holds ||= if reservation.persisted?
      ReservationHold.where(reservation_id: reservation.id).includes(item_pool: :reservation_policy).to_a
    else
      []
    end
  end
end
