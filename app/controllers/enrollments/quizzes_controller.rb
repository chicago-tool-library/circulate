module Enrollments
  class QuizzesController < BaseController
    enrollment_step :orientation

    include QuizFlow

    private

    def quiz_question_url_for(number)
      enrollment_quiz_question_url(program, number)
    end

    def after_quiz_url
      enrollment_orientation_url(program)
    end
  end
end
