require "test_helper"

module Admin
  class ReservationsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      sign_in create(:admin_user)
    end

    test "lists the reservation's slots once even when they're also upcoming" do
      pickup, dropoff = [2.days, 5.days].map { |offset|
        start = offset.from_now.at_noon
        create(:event, calendar_id: Event.appointment_slot_calendar_id, start:, finish: start + 1.hour)
      }
      reservation = create(:reservation, pickup_event: pickup, dropoff_event: dropoff)

      get edit_admin_reservation_url(reservation)

      assert_response :success
      %w[pickup_event_id dropoff_event_id].each do |field|
        [pickup, dropoff].each do |event|
          assert_select "#reservation_#{field} option[value='#{event.id}']", count: 1
        end
      end
    end

    test "staff can save a reservation with more items than its policies allow" do
      tents = create(:reservation_policy, maximum_items_per_reservation: 2)
      item_pool = create(:item_pool, :unnumbered, unnumbered_count: 5, reservation_policy: tents)
      reservation = create(:reservation)
      hold = create(:reservation_hold, reservation:, item_pool:, quantity: 2)

      patch admin_reservation_url(reservation), params: {reservation: {reservation_holds_attributes: {"0" => {id: hold.id, quantity: 4}}}}

      assert_redirected_to admin_reservation_url(reservation)
      assert_equal 4, hold.reload.quantity
    end
  end
end
