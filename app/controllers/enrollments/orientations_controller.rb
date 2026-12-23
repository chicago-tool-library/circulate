module Enrollments
  class OrientationsController < BaseController
    enrollment_step :orientation

    def show
      @document = Document.borrow_policy.first!
    end

    def create
      if quiz_enabled? && quiz_questions.any? { |question| quiz_answer_for(question).nil? }
        redirect_to enrollment_quiz_url(program), status: :see_other
        return
      end

      @enrollment.update!(orientation_completed_at: Time.current) unless @enrollment.step_done?(:orientation)
      continue_enrollment
    end
  end
end
