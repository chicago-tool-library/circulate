module Enrollments
  class DemographicsController < BaseController
    enrollment_step :demographics

    def show
      @response = demographic_response
    end

    def update
      demographic_response.update!(answers: answer_params)
      continue_enrollment
    end

    private

    def demographic_response
      current_member.demographic_response || DemographicResponse.new(member: current_member)
    end

    def answer_params
      permitted = DemographicResponse::QUESTIONS.map { |question| question.multiple ? {question.key => []} : question.key }
      params.fetch(:demographics, {}).permit(*permitted)
    end
  end
end
