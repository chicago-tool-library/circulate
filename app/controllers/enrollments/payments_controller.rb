module Enrollments
  # Paying for a tool library membership, online through Square or in person.
  class PaymentsController < BaseController
    MAX_ORDER_LOOKUPS = 10

    enrollment_step :payment

    def show
      @form = MembershipPaymentForm.new
    end

    def create
      @form = MembershipPaymentForm.new(form_params)
      return render :show, status: :unprocessable_content unless @form.valid?

      result = checkout.checkout_url(
        amount: @form.amount,
        email: current_member.email,
        return_to: callback_enrollment_payment_url(program),
        member_id: current_member.id,
        date: Date.current
      )

      if result.success?
        redirect_to result.value, status: :see_other, allow_other_host: true
      else
        Rails.logger.error(result.error)
        redirect_to enrollment_payment_url(program), error: "There was a problem connecting to our payment processor.", status: :see_other
      end
    end

    def skip
      finish_without_payment
    end

    def callback
      order_id = params[:orderId]
      return payment_not_confirmed if order_id.blank? || Adjustment.exists?(square_transaction_id: order_id)

      result = checkout.fetch_order(order_id:)

      if result.success?
        record_payment(result.value, order_id)
      elsif result.error.first[:code] == "NOT_FOUND" && another_order_lookup?
        render "signup/payments/wait", layout: nil
      else
        Rails.logger.error(result.error)
        payment_not_confirmed
      end
    end

    private

    def record_payment(amount, order_id)
      session.delete(:order_lookups)
      completed = @enrollment.complete! do
        Membership.create_for_member(current_member, amount:, square_transaction_id: order_id, source: "square")
      end
      send_welcome_email(amount: amount.cents) if completed
      redirect_to enrollment_confirmation_url(program), status: :see_other
    end

    # Square can take a little while to know about an order that was just paid
    def another_order_lookup?
      session[:order_lookups] = session[:order_lookups].to_i + 1
      session[:order_lookups] <= MAX_ORDER_LOOKUPS
    end

    def payment_not_confirmed
      session.delete(:order_lookups)
      redirect_to enrollment_payment_url(program), status: :see_other,
        error: "We couldn't confirm your payment. If you already paid, please don't pay again. Contact the library and we'll sort it out."
    end

    def form_params
      params.require(:membership_payment_form).permit(:amount_dollars)
    end

    def checkout
      SquareCheckout.new(
        access_token: ENV.fetch("SQUARE_ACCESS_TOKEN"),
        location_id: ENV.fetch("SQUARE_LOCATION_ID"),
        environment: ENV.fetch("SQUARE_ENVIRONMENT")
      )
    end
  end
end
