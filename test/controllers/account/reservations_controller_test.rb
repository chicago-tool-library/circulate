require "test_helper"

module Account
  class ReservationsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @member = create(:verified_member_with_membership)
      sign_in @member.user
    end

    test "deletes a pending reservation and its holds" do
      reservation = create(:reservation, member: @member)
      hold = hold_for(reservation)

      assert_difference("Reservation.count", -1) do
        delete account_reservation_url(reservation)
      end

      assert_redirected_to account_reservations_url
      refute ReservationHold.exists?(hold.id)
    end

    test "clears the current reservation when it's deleted" do
      reservation = create(:reservation, member: @member)
      post account_current_reservation_url, params: {reservation_id: reservation.id}

      delete account_reservation_url(reservation)

      assert_nil session[:reservation_id]
    end

    test "doesn't delete a reservation that's been submitted" do
      reservation = create(:reservation, member: @member, status: "requested")

      assert_no_difference("Reservation.count") do
        delete account_reservation_url(reservation)
      end

      assert_redirected_to account_reservation_url(reservation)
      assert_equal "This reservation has already been submitted and can't be deleted.", flash[:error]
    end

    test "lists the reservation's slots once even when they're also upcoming" do
      pickup, dropoff = [2.days, 5.days].map { |offset|
        start = offset.from_now.at_noon
        create(:event, calendar_id: Event.appointment_slot_calendar_id, start:, finish: start + 1.hour)
      }
      reservation = create(:reservation, member: @member, pickup_event: pickup, dropoff_event: dropoff)

      get edit_account_reservation_url(reservation)

      assert_response :success
      %w[pickup_event_id dropoff_event_id].each do |field|
        [pickup, dropoff].each do |event|
          assert_select "#reservation_#{field} option[value='#{event.id}']", count: 1
        end
      end
    end

    test "can edit and update a reservation that hasn't been submitted" do
      reservation = create(:reservation, member: @member)

      get edit_account_reservation_url(reservation)
      assert_response :success

      patch account_reservation_url(reservation), params: {reservation: {name: "New name"}}
      assert_redirected_to account_reservation_url(reservation)
      assert_equal "New name", reservation.reload.name
    end

    test "can't edit or update a reservation once it's submitted" do
      reservation = create(:reservation, member: @member, status: "requested")

      get edit_account_reservation_url(reservation)
      assert_redirected_to account_reservation_url(reservation)
      assert_equal "This reservation has already been submitted and can't be changed.", flash[:error]

      patch account_reservation_url(reservation), params: {reservation: {name: "New name"}}
      assert_redirected_to account_reservation_url(reservation)
      assert_not_equal "New name", reservation.reload.name
    end

    test "account pages see the current reservation" do
      reservation = create(:reservation, member: @member)
      post account_current_reservation_url, params: {reservation_id: reservation.id}

      get account_reservations_url

      assert_equal reservation, controller.send(:current_reservation)
    end

    test "only lists the member's own upcoming reservations" do
      mine = create(:reservation, member: @member)
      theirs = other_members_reservation

      get account_reservations_url

      assert_response :success
      assert_select "##{dom_id(mine)}"
      assert_select "##{dom_id(theirs)}", count: 0
    end

    test "only lists the member's own past reservations" do
      mine = create(:reservation, member: @member)
      theirs = other_members_reservation
      [mine, theirs].each { |reservation| reservation.update_columns(started_at: 10.days.ago, ended_at: 9.days.ago) }

      get past_account_reservations_url

      assert_response :success
      assert_select "##{dom_id(mine)}"
      assert_select "##{dom_id(theirs)}", count: 0
    end

    # Each of these is a separate test because a not found response doesn't save the session,
    # which signs the user out for any later request in the same test.
    test "can't view another member's reservation" do
      get account_reservation_url(other_members_reservation)

      assert_response :not_found
    end

    test "can't change another member's reservation" do
      reservation = other_members_reservation

      patch account_reservation_url(reservation), params: {reservation: {name: "Mine now"}}

      assert_response :not_found
      assert_not_equal "Mine now", reservation.reload.name
    end

    test "can't delete another member's reservation" do
      reservation = other_members_reservation

      assert_no_difference("Reservation.count") do
        delete account_reservation_url(reservation)
      end
      assert_response :not_found
    end

    private

    def other_members_reservation
      create(:reservation, member: create(:verified_member_with_membership))
    end

    def hold_for(reservation)
      create(:reservation_hold, reservation:, item_pool: create(:reservable_item).item_pool)
    end
  end
end
