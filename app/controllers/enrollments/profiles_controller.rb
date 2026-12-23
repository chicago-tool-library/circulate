module Enrollments
  # This is where someone with just an account gets their Member record.
  class ProfilesController < BaseController
    enrollment_step :profile

    before_action :load_member

    def show
    end

    def update
      if @member.update(member_params)
        continue_enrollment
      else
        render :show, status: :unprocessable_content
      end
    end

    private

    def load_member
      @member = current_member || Member.new(
        user: current_user,
        email: current_user.email,
        reminders_via_email: true,
        reminders_via_text: true,
        receive_newsletter: true
      )
    end

    def member_params
      params.require(:member).permit(
        :full_name, :preferred_name, :phone_number, :postal_code, :address1, :address2,
        :desires, :reminders_via_text, :receive_newsletter, :volunteer_interest, pronouns: []
      )
    end
  end
end
