module Enrollments
  # The steps for joining a program from an account. Unlike the original signup
  # wizard, everything hangs off the signed-in user, so there's no session to
  # time out and people can stop and pick it up later.
  class BaseController < ApplicationController
    include PolicyQuizStep

    STEP_NAMES = {
      orientation: "Rules",
      quiz: "Quiz",
      profile: "Profile",
      demographics: "About You",
      agreement: "Agreement",
      payment: "Payment",
      card: "Card",
      complete: "Complete"
    }

    before_action :require_open_program
    before_action :require_account
    before_action :load_enrollment
    before_action :load_steps
    before_action :set_page_title

    helper_method :program

    layout "steps"

    # Declares which step a controller is for. People can go back to steps
    # they've done, but can't skip ahead.
    def self.enrollment_step(step)
      before_action do
        if @enrollment.completed? || !@enrollment.reached?(step)
          continue_enrollment
        else
          activate_step(step)
        end
      end
    end

    private

    def program
      params[:program]
    end

    def require_open_program
      open = (program == "tools") ? current_library.allow_members? : FeatureFlags.reservable_items_enabled?
      return if FeatureFlags.account_first_signup_enabled? && open

      @hide_steps = true
      render_not_found
    end

    # Someone following a link straight to a program makes an account first and
    # then comes right back.
    def require_account
      return if user_signed_in?

      store_location_for(:user, request.fullpath) if request.get?
      redirect_to new_signup_account_url
    end

    def load_enrollment
      @enrollment = current_user.enrollment_in(program)
      redirect_to enrollment_program_url(program) if @enrollment.nil?
    end

    def continue_enrollment
      if @enrollment.completed?
        redirect_to enrollment_confirmation_url(program), status: :see_other
      elsif (step = @enrollment.next_step)
        redirect_to public_send(:"enrollment_#{step}_url", program), status: :see_other
      else
        finish_enrollment
      end
    end

    # Joining the tool library without paying leaves staff a pending membership
    # to start when the member comes in.
    def finish_enrollment
      completed = @enrollment.complete! do
        Membership.create_for_member(current_member) if @enrollment.tools? && current_member.memberships.none?
      end
      send_welcome_email if completed
      redirect_to enrollment_confirmation_url(program), status: :see_other
    end

    def send_welcome_email(**details)
      MemberMailer.with(member: current_member, **details).welcome_message.deliver_later if @enrollment.tools?
    end

    def load_steps
      @steps = [*@enrollment.steps, :complete].flat_map { |step|
        path = public_send(:"enrollment_#{step}_path", program) if step != :complete && @enrollment.reached?(step)
        steps = [Step.new(step, name: STEP_NAMES.fetch(step), path:)]
        steps << Step.new(:quiz, name: STEP_NAMES[:quiz], path: enrollment_quiz_path(program)) if step == :orientation && quiz_enabled?
        steps
      }
    end

    def activate_step(step_id)
      @steps.each { |step| step.active = (step.id == step_id) }
      @active_step = @steps.find(&:active)
    end

    def set_page_title
      @page_title = (program == "tools") ? "Join the Tool Library" : "Rent Camping Gear"
    end
  end
end
