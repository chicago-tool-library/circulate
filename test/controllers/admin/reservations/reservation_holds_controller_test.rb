require "test_helper"

module Admin
  module Reservations
    class ReservationHoldsControllerTest < ActionDispatch::IntegrationTest
      include Devise::Test::IntegrationHelpers

      setup do
        sign_in create(:admin_user)

        tents = create(:reservation_policy, name: "Tents", maximum_items_per_reservation: 2)
        @item_pool = create(:item_pool, :unnumbered, unnumbered_count: 5, reservation_policy: tents)
        @reservation = create(:reservation, :requested)
      end

      test "staff can add more items than the reservation policy allows" do
        post admin_reservation_reservation_holds_url(@reservation), params: {reservation_hold: {item_pool_id: @item_pool.id, quantity: 3}}

        assert_redirected_to admin_reservation_url(@reservation)
        assert_equal 3, @reservation.reservation_holds.reload.sole.quantity
      end

      test "staff can increase a hold past the reservation policy's limit" do
        hold = create(:reservation_hold, reservation: @reservation, item_pool: @item_pool, quantity: 2)

        patch admin_reservation_reservation_hold_url(@reservation, hold), params: {reservation_hold: {quantity: 4}}, as: :turbo_stream

        assert_response :success
        assert_equal 4, hold.reload.quantity
      end

      test "the reservation page warns that it's over the limit" do
        create(:reservation_hold, reservation: @reservation, item_pool: @item_pool, quantity: 3, staff_updating: true)

        get admin_reservation_url(@reservation)

        assert_match "Reservation has 3 items from reservation policy Tents, more than its limit of 2 per reservation", response.body
      end
    end
  end
end
