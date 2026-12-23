module Enrollments
  # Explains a program and starts, or picks up, someone's enrollment in it.
  class ProgramsController < BaseController
    skip_before_action :load_enrollment, :load_steps
    before_action :redirect_joined_user

    def show
      @enrollment = current_user.enrollment_in(program)
      return continue_enrollment if @enrollment

      @hide_steps = true
    end

    def create
      @enrollment = current_user.enrollments.find_or_create_by!(program:)
      continue_enrollment
    end

    private

    def redirect_joined_user
      case ProgramStatus.new(current_user, program).state
      when :enrolled, :pending then redirect_to account_home_url, status: :see_other
      when :ended then redirect_to renewal_url, status: :see_other
      end
    end
  end
end
