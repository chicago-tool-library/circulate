module Admin
  module Members
    class PaymentsController < BaseController
      SALES_WINDOW = 24.hours

      def new
        @payment = Payment.new(amount_dollars: default_payment_value)
        load_payment_options
      end

      def create
        @payment = Payment.new(payment_params)

        if @payment.valid?
          Adjustment.record_member_payment(@member, @payment.amount, @payment.payment_source)
          redirect_to admin_member_path(@member), success: "Payment recorded.", status: :see_other
        else
          load_payment_options
          render :new, status: :unprocessable_content
        end
      end

      private

      def load_payment_options
        @amount_due = default_payment_value
        return unless FeatureFlags.staff_payments_enabled?

        load_card_charge if FeatureFlags.stripe_payments_enabled?
        load_square_sales
      end

      def load_card_charge
        @payment_methods = @member.user.payment_methods.active
        # An attempt we couldn't confirm comes back with its token, see CardChargesController
        attempt = params.fetch(:card_charge, {}).permit(:token, :amount_dollars, :payment_method_id)
        @card_charge = CardCharge.new({amount_dollars: @amount_due, token: SecureRandom.uuid}.merge(attempt.to_h.symbolize_keys))
      end

      def load_square_sales
        result = SquareSales.build.unrecorded(since: SALES_WINDOW.ago)
        if result.success?
          # Sales that match what's owed come first, newest first within each group
          @square_sales = result.value.partition { |sale| sale.amount == @amount_due }.flatten
        else
          Rails.logger.error(result.error)
        end
      end

      def default_payment_value
        Money.new([-@member.account_balance, 0].max)
      end

      def payment_params
        params.require(:admin_payment).permit(:amount_dollars, :payment_source)
      end
    end
  end
end
