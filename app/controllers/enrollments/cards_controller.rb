module Enrollments
  # Saving a card for camping rentals. People who'd rather pay another way can
  # carry on without one.
  class CardsController < BaseController
    enrollment_step :card

    def show
      @payment_method = saved_cards.last
      return if @payment_method

      result = checkout.prepare_to_collect_payment_info(current_user)
      if result.success?
        @intent_secret = result.value
      else
        Rails.logger.error(result.error)
      end
    end

    # Finishes with whatever card they do or don't have saved
    def create
      finish_enrollment
    end

    # Where Stripe sends people after saving a card
    def callback
      checkout.sync_payment_methods(current_user)

      if saved_cards.any?
        finish_enrollment
      else
        redirect_to enrollment_card_url(program), status: :see_other, error: "Your card wasn't saved. Please try again, or choose to pay another way."
      end
    end

    private

    def saved_cards
      current_user.payment_methods.active.order(:created_at)
    end

    def checkout
      @checkout ||= StripeCheckout.build
    end
  end
end
