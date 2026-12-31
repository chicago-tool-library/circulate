# Stands in for Square's API, so tests can say which orders exist and who they
# were for. Any other order ID gets the error Square gives for an unknown order.
module SquareHelper
  Response = Struct.new(:body, :errors) do
    def success?
      errors.nil?
    end
  end
  Body = Struct.new(:order)

  # The reference ID is the one SquareCheckout#checkout_url gives Square
  def square_order(member, amount_cents: 4200)
    {
      reference_id: "20261227-#{member.id}",
      tenders: [{amount_money: {amount: amount_cents, currency: "USD"}}]
    }
  end

  def stub_square_orders(orders, &block)
    orders_api = Object.new
    orders_api.define_singleton_method(:retrieve_order) do |order_id:|
      order = orders[order_id]
      order ? Response.new(Body.new(order)) : Response.new(nil, [{code: "NOT_FOUND"}])
    end
    client = Struct.new(:orders).new(orders_api)

    Square::Client.stub(:new, client, &block)
  end
end
