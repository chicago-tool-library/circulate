require "test_helper"

module Account
  class CurrentReservationsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @member = create(:verified_member_with_membership)
      sign_in @member.user
    end

    test "selects a pending reservation" do
      reservation = create(:reservation, member: @member)

      post account_current_reservation_url, params: {reservation_id: reservation.id}

      assert_equal reservation.id, session[:reservation_id]
    end

    test "doesn't select a submitted reservation" do
      reservation = create(:reservation, member: @member, status: "requested")

      post account_current_reservation_url, params: {reservation_id: reservation.id}

      assert_nil session[:reservation_id]
      assert_equal "#{reservation.name} has already been submitted, so items can't be added to it.", flash[:error]
    end

    test "a reservation stops being current once it's submitted" do
      reservation = create(:reservation, member: @member)
      post account_current_reservation_url, params: {reservation_id: reservation.id}

      put account_reservation_submission_url(reservation)

      assert_equal "requested", reservation.reload.status
      assert_nil session[:reservation_id]
    end

    test "a submitted reservation isn't treated as current" do
      reservation = create(:reservation, member: @member)
      post account_current_reservation_url, params: {reservation_id: reservation.id}
      reservation.update!(status: "requested")

      get item_pool_url(create(:item_pool))

      assert_nil controller.send(:current_reservation)
      assert_select "input[type=submit][value='Add to Reservation']", count: 0
    end
  end
end
