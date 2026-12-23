module Admin
  class CardCharge
    include ActiveModel::Model

    attr_accessor :amount_dollars
    attr_accessor :payment_method_id
    attr_accessor :token # names this attempt, see StripeCheckout#charge

    validates_numericality_of :amount_dollars,
      greater_than_or_equal_to: 1, less_than_or_equal_to: 500
    validates_presence_of :payment_method_id, :token

    def amount
      Money.from_amount(amount_dollars.to_d)
    end
  end
end
