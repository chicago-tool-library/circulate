module Enrollments
  class AgreementsController < BaseController
    enrollment_step :agreement

    def show
      @document = Document.agreement.first!
      @acceptance = AgreementAcceptance.new
    end

    def create
      @acceptance = current_member.acceptances.new(acceptance_params)

      if @acceptance.save
        continue_enrollment
      else
        @document = Document.agreement.first!
        render :show, status: :unprocessable_content
      end
    end

    private

    def acceptance_params
      params.require(:agreement_acceptance).permit(:terms)
    end
  end
end
