module Admin
  module Members
    class CardChargesController < BaseController
      def create
        @charge = CardCharge.new(charge_params)
        return retry_payment(@charge.errors.full_messages.to_sentence) unless @charge.valid?

        payment_method = @member.user.payment_methods.active.find(@charge.payment_method_id)
        result = StripeCheckout.build.charge(
          payment_method,
          @charge.amount,
          idempotency_key: "card-charge-#{@member.id}-#{@charge.token}",
          description: "#{current_library.name} payment",
          metadata: {circulate_member_id: @member.id, circulate_staff_user_id: current_user.id}
        )

        if result.success?
          record(result.value)
          redirect_to admin_member_memberships_path(@member), status: :see_other,
            success: "Charged #{@charge.amount.format} to #{payment_method.display_brand.titleize} #{payment_method.last_four}."
        else
          handle_failure(result.error)
        end
      end

      private

      def record(payment_intent)
        Adjustment.record_member_payment(@member, Money.new(payment_intent.amount), "stripe", stripe_payment_intent_id: payment_intent.id)
      rescue ActiveRecord::RecordNotUnique
        # The same attempt was submitted twice. It was charged once and is already recorded.
      end

      def handle_failure(error)
        Rails.logger.error("Card charge failed for member #{@member.id}: #{error.class} #{error.message}")

        case error
        when Stripe::CardError
          retry_payment("The card was not charged: #{error.message}")
        when Stripe::APIConnectionError, Stripe::APIError, Stripe::IdempotencyError, StripeCheckout::ChargeIncompleteError
          # We can't tell whether the card was charged, so another try has to reuse this attempt's token
          retry_payment(
            "We couldn't confirm this charge. Trying again with the same card and amount won't charge the member twice.",
            card_charge: {token: @charge.token, amount_dollars: @charge.amount_dollars, payment_method_id: @charge.payment_method_id}
          )
        else
          retry_payment("The card was not charged. There was a problem with our payment processor.")
        end
      end

      def retry_payment(message, **params)
        redirect_to new_admin_member_payment_path(@member, **params), error: message, status: :see_other
      end

      def charge_params
        params.require(:admin_card_charge).permit(:amount_dollars, :payment_method_id, :token)
      end
    end
  end
end
