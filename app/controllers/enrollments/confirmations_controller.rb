module Enrollments
  class ConfirmationsController < BaseController
    def show
      return continue_enrollment unless @enrollment.completed?

      activate_step(:complete)
      membership = current_member.last_membership if @enrollment.tools?
      @amount = membership.amount if membership&.adjustment
    end
  end
end
