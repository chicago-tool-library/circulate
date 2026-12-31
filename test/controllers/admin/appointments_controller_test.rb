require "application_system_test_case"

module Admin
  class AppointmentsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @appointment = FactoryBot.build(:appointment)
      @user = FactoryBot.create(:user)
      @member = FactoryBot.create(:member, user: @user)
      @hold = FactoryBot.create(:hold, member: @member)
      @appointment.holds << @hold
      @loan = create(:loan, member: @member)
      @appointment.loans << @loan
      @appointment.member = @member
      @appointment.starts_at = "2020-10-05 7:00AM"
      @appointment.ends_at = "2020-10-05 8:00AM"
      @appointment.save

      @user = create(:admin_user)
      sign_in @user
    end

    test "index page includes links to item and member" do
      day = @appointment.starts_at.strftime("%F")
      get admin_appointments_path(day: day)

      assert_select "a[href=?]", admin_item_path(@hold.item)
      assert_select "a[href=?]", admin_member_path(@appointment.member)
    end

    test "allows admins to modify appointment time range" do
      starts_at = Time.current
      ends_at = starts_at + 2.hours

      put admin_appointment_path(@appointment), params: {appointment: {time_range_string: "#{starts_at}..#{ends_at}"}}
      assert_redirected_to admin_appointments_url

      @appointment.reload
      assert_equal @appointment.starts_at.to_i, starts_at.to_i
      assert_equal @appointment.ends_at.to_i, ends_at.to_i
    end

    test "renders show page with items to pickup and drop off" do
      assert_nothing_raised do
        get admin_appointment_path(@appointment)
      end
    end

    test "cannot reach another library's appointment" do
      appointment = ActsAsTenant.with_tenant(create(:library, hostname: "other.example.com")) { create(:appointment_with_holds) }

      requests = {
        "show" => -> { get admin_appointment_path(appointment) },
        "edit" => -> { get edit_admin_appointment_path(appointment) },
        "update" => -> { put admin_appointment_path(appointment), params: {appointment: {comment: "changed"}} },
        "pull" => -> { post admin_appointment_pull_path(appointment), as: :turbo_stream },
        "undo pull" => -> { delete admin_appointment_pull_path(appointment), as: :turbo_stream },
        "complete" => -> { post admin_appointment_completion_path(appointment), as: :turbo_stream },
        "undo complete" => -> { delete admin_appointment_completion_path(appointment), as: :turbo_stream },
        "detail pull" => -> { post admin_appointment_detail_pull_path(appointment), as: :turbo_stream },
        "undo detail pull" => -> { delete admin_appointment_detail_pull_path(appointment), as: :turbo_stream },
        "detail complete" => -> { post admin_appointment_detail_completion_path(appointment), as: :turbo_stream },
        "undo detail complete" => -> { delete admin_appointment_detail_completion_path(appointment), as: :turbo_stream },
        "check out" => -> { post admin_appointment_checkouts_path(appointment), params: {hold_ids: []} },
        "check in" => -> { post admin_appointment_checkins_path(appointment), params: {loan_ids: []} },
        "add hold" => -> { post admin_appointment_holds_path(appointment), params: {appointment_hold: {item_id: @hold.item.complete_number}} },
        "add loan" => -> { post admin_appointment_loans_path(appointment), params: {appointment_loan: {item_id: @loan.item.complete_number}} },
        "complete from report" => -> { post complete_admin_reports_unfinished_appointment_path(appointment) },
        "destroy" => -> { delete admin_appointment_path(appointment) }
      }

      requests.each do |name, request|
        # A 404 does not persist the session, so every request signs in again.
        sign_in @user
        request.call
        assert_response :not_found, name
      end

      sign_in @user
      get admin_appointments_path(day: appointment.starts_at.strftime("%F"))
      assert_response :success
      assert_select "a[href=?]", admin_appointment_path(appointment), count: 0
    end

    test "labels a hold that timed out as expired, not checked-out" do
      appointment = build(:appointment, member: @member)
      appointment.holds << create(:hold, :expired, member: @member)
      appointment.save!

      get admin_appointment_path(appointment)

      assert_select "em", text: "Hold expired without pickup"
      assert_select "em", text: "Item checked-out", count: 0
    end

    test "labels a hold that was actually picked up as checked-out" do
      appointment = build(:appointment, member: @member)
      loan = create(:loan, member: @member)
      appointment.holds << create(:hold, :ended, member: @member, loan: loan)
      appointment.save!

      get admin_appointment_path(appointment)

      assert_select "em", text: "Item checked-out"
    end

    test "banners unfinished appointments on the index when any exist" do
      create(:appointment, holds: [create(:hold)], pulled_at: 2.days.ago,
        starts_at: 2.days.ago, ends_at: 2.days.ago + 1.hour)

      get admin_appointments_path(day: Date.current.strftime("%F"))

      assert_select "a[href=?]", admin_reports_unfinished_appointments_path
    end
  end
end
