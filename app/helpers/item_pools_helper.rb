module ItemPoolsHelper
  # How often an item pool's periodic fee is charged, e.g. "day", "week", "2 weeks", or "10 days"
  def fee_period_name(days)
    if days == 1
      "day"
    elsif days == 7
      "week"
    elsif (days % 7).zero?
      "#{days / 7} weeks"
    else
      "#{days} days"
    end
  end

  # A plain-language description of what it costs to borrow one item from a pool, e.g.
  # "$5.00 to borrow each one, plus $2.00 per day". Returns nil for pools without fees.
  def item_pool_fee_description(item_pool)
    return unless item_pool.usage_fee?

    usage_fee = item_pool.usage_fee.format if item_pool.usage_fee.positive?
    periodic_fee = "#{item_pool.periodic_fee.format} per #{fee_period_name(item_pool.periodic_fee_period)}" if item_pool.periodic_fee.positive?

    if usage_fee && periodic_fee
      "#{usage_fee} to borrow each one, plus #{periodic_fee}"
    elsif usage_fee
      "#{usage_fee} each time you borrow one"
    else
      "#{periodic_fee} for each one you borrow"
    end
  end

  # A reservation fee for members, which reads "Free" rather than "$0.00"
  def reservation_fee_amount(amount)
    amount.zero? ? "Free" : amount.format
  end

  # Explains how partial periods are charged, or nil when the fee isn't charged by period
  def item_pool_fee_period_note(item_pool)
    days = item_pool.periodic_fee_period
    return if item_pool.periodic_fee.zero? || days == 1

    if days == 7
      "A partial week is charged as a full week."
    else
      "Each #{days}-day period you start is charged in full."
    end
  end
end
