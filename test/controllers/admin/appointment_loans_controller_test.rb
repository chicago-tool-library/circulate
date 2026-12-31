require "test_helper"

module Admin
  class AppointmentLoansControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @member = create(:verified_member_with_membership)
      @loan = create(:loan, member: @member)
      @appointment = create(:appointment, member: @member, loans: [@loan])
    end

    test "staff can add and remove items" do
      other_loan = create(:loan, member: @member)
      sign_in create(:admin_user)

      assert_difference("@appointment.loans.count", 1) do
        post admin_appointment_loans_path(@appointment), params: {appointment_loan: {item_id: other_loan.item.id}}
      end
      assert_redirected_to admin_appointment_path(@appointment)

      assert_difference("@appointment.loans.count", -1) do
        delete admin_appointment_loan_path(@appointment, @loan)
      end
      assert_redirected_to admin_appointment_path(@appointment)
    end

    test "only staff can add or remove items" do
      other_loan = create(:loan, member: @member)

      {nil => new_user_session_url, create(:verified_member_with_membership).user => root_url}.each do |user, redirect_url|
        sign_out :user
        sign_in user if user

        assert_no_difference("AppointmentLoan.count") do
          post admin_appointment_loans_path(@appointment), params: {appointment_loan: {item_id: other_loan.item.id}}
          assert_redirected_to redirect_url

          delete admin_appointment_loan_path(@appointment, @loan)
          assert_redirected_to redirect_url
        end
      end
    end
  end
end
