# Reads payments taken in Square, on any device or app, so staff can match one to a member.
# Nothing in Square needs to know about Circulate: no paired terminal and no webhooks.
class SquareSales
  Sale = Data.define(:id, :order_id, :amount, :taken_at, :tender)

  PAGE_SIZE = 100 # Square's maximum

  def self.build
    new(
      access_token: ENV.fetch("SQUARE_ACCESS_TOKEN"),
      location_id: ENV.fetch("SQUARE_LOCATION_ID"),
      environment: ENV.fetch("SQUARE_ENVIRONMENT")
    )
  end

  def initialize(access_token:, location_id:, environment: "production")
    @client = Square::Client.new(access_token: access_token, environment: environment)
    @location_id = location_id
  end

  # The newest sales since the given time that Circulate has no record of
  def unrecorded(since:)
    request do
      response = @client.payments.list_payments(
        begin_time: since.utc.iso8601,
        location_id: @location_id,
        sort_order: "DESC",
        limit: PAGE_SIZE
      )
      next Result.failure(response.errors) unless response.success?

      # The body is a bare hash when Square has no payments to list
      sales = Array(response.body.to_h[:payments]).select { |payment| usable?(payment) }.map { |payment| build_sale(payment) }
      Result.success(reject_recorded(sales))
    end
  end

  def find(id)
    request do
      response = @client.payments.get_payment(payment_id: id)
      next Result.failure(response.errors) unless response.success?

      payment = response.body.payment
      next Result.failure("Square payment #{id} can't be recorded") unless usable?(payment)

      Result.success(build_sale(payment))
    end
  end

  private

  def request
    yield
  rescue Square::APIException, Faraday::Error => e
    Result.failure(e)
  end

  def usable?(payment)
    payment[:status] == "COMPLETED" &&
      payment[:location_id] == @location_id &&
      payment.dig(:amount_money, :currency) == "USD" &&
      payment.dig(:refunded_money, :amount).to_i.zero?
  end

  def build_sale(payment)
    Sale.new(
      id: payment[:id],
      order_id: payment[:order_id],
      amount: Money.new(payment.dig(:amount_money, :amount)), # leaves out any tip
      taken_at: Time.zone.parse(payment[:created_at]),
      tender: tender(payment)
    )
  end

  def tender(payment)
    card = payment.dig(:card_details, :card)
    return payment[:source_type].to_s.humanize unless card

    "#{card[:card_brand].to_s.titleize} #{card[:last_4]}"
  end

  # Online checkouts are recorded by order id, counter sales by payment id
  def reject_recorded(sales)
    payment_ids = Adjustment.where(square_payment_id: sales.map(&:id)).pluck(:square_payment_id)
    order_ids = Adjustment.where(square_transaction_id: sales.filter_map(&:order_id)).pluck(:square_transaction_id)

    sales.reject { |sale| payment_ids.include?(sale.id) || order_ids.include?(sale.order_id) }
  end
end
