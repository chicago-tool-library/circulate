module AdjustmentsHelper
  def adjustment_payment_source_options
    Admin::Payment.payment_sources
  end
end
