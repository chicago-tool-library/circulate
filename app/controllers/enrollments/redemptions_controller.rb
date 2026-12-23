module Enrollments
  class RedemptionsController < BaseController
    enrollment_step :payment

    def new
      @form = GiftMembershipRedemptionForm.new
    end

    def create
      @form = GiftMembershipRedemptionForm.new(form_params)
      return render :new, status: :unprocessable_content unless @form.valid?

      completed = @enrollment.complete! do
        GiftMembership.find(@form.gift_membership_id).redeem(Membership.create_for_member(current_member))
      end
      send_welcome_email if completed
      redirect_to enrollment_confirmation_url(program), status: :see_other
    end

    private

    def form_params
      params.require(:gift_membership_redemption_form).permit(:code)
    end
  end
end
