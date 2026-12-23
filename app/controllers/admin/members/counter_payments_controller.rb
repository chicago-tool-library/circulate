module Admin
  module Members
    # Records a sale that was already paid for in Square, on whatever device staff used
    class CounterPaymentsController < BaseController
      def create
        # Ask Square again rather than trusting an amount from the page
        result = SquareSales.build.find(params.require(:square_payment_id))

        if result.success?
          sale = result.value
          Adjustment.record_member_payment(@member, sale.amount, "square", square_payment_id: sale.id)
          redirect_to admin_member_memberships_path(@member), success: "Recorded the #{sale.amount.format} Square sale.", status: :see_other
        else
          Rails.logger.error(result.error)
          redirect_to new_admin_member_payment_path(@member), error: "We couldn't find that sale in Square, so nothing was recorded.", status: :see_other
        end
      rescue ActiveRecord::RecordNotUnique
        redirect_to new_admin_member_payment_path(@member), error: "That sale has already been recorded.", status: :see_other
      end
    end
  end
end
