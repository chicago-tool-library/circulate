require "test_helper"

module Account
  # Adding items to a reservation from an item pool page
  class ReservationHoldsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @member = create(:verified_member_with_membership)
      sign_in @member.user
      @item_pool = create(:item_pool, :unnumbered, unnumbered_count: 5)
    end

    test "adds items to a pending reservation" do
      reservation = create(:reservation, member: @member)

      assert_difference("reservation.reservation_holds.count") do
        post account_reservation_holds_url, params: {reservation_hold: {reservation_id: reservation.id, item_pool_id: @item_pool.id, quantity: 2}}
      end
      assert_redirected_to item_pool_url(@item_pool)
    end

    test "doesn't add items to a submitted reservation" do
      %w[requested approved borrowed].each do |status|
        reservation = create(:reservation, member: @member, status:)

        assert_no_difference("ReservationHold.count", status) do
          post account_reservation_holds_url, params: {reservation_hold: {reservation_id: reservation.id, item_pool_id: @item_pool.id, quantity: 1}}
        end
        assert_redirected_to item_pool_url(@item_pool)
        assert_equal "#{reservation.name} has already been submitted, so its items can't be changed.", flash[:error]
      end
    end

    test "doesn't change or remove items on a submitted reservation" do
      reservation = create(:reservation, member: @member)
      hold = create(:reservation_hold, reservation:, item_pool: @item_pool, quantity: 1)
      reservation.update!(status: "requested")

      patch account_reservation_hold_url(hold), params: {reservation_hold: {quantity: 3}}
      assert_equal 1, hold.reload.quantity

      assert_no_difference("ReservationHold.count") do
        delete account_reservation_hold_url(hold)
      end
    end

    test "only changes the quantity of an item" do
      reservation = create(:reservation, member: @member)
      hold = create(:reservation_hold, reservation:, item_pool: @item_pool, quantity: 1)
      other_item_pool = create(:item_pool, :unnumbered, unnumbered_count: 5)
      other_members_reservation = create(:reservation, member: create(:verified_member_with_membership))
      submitted_reservation = create(:reservation, member: @member, status: "requested")

      [other_members_reservation, submitted_reservation, create(:reservation, member: @member)].each do |other_reservation|
        patch account_reservation_hold_url(hold), params: {reservation_hold: {reservation_id: other_reservation.id, item_pool_id: other_item_pool.id, quantity: 2}}

        hold.reload
        assert_equal reservation, hold.reservation
        assert_equal @item_pool, hold.item_pool
        assert_equal 2, hold.quantity
      end
      assert_empty other_members_reservation.reservation_holds
      assert_empty submitted_reservation.reservation_holds
    end

    test "doesn't add more items than the reservation policy allows" do
      tents = create(:reservation_policy, name: "Tents", maximum_items_per_reservation: 2)
      @item_pool.update!(reservation_policy: tents)
      reservation = create(:reservation, member: @member)

      assert_no_difference("ReservationHold.count") do
        post account_reservation_holds_url, params: {reservation_hold: {reservation_id: reservation.id, item_pool_id: @item_pool.id, quantity: 3}}
      end
      assert_redirected_to item_pool_url(@item_pool)
      assert_equal "#{@item_pool.name} could not be added: Quantity can be at most 2.", flash[:error]
    end

    test "item page caps the quantity at the item limit" do
      tents = create(:reservation_policy, name: "Tents", maximum_items_per_reservation: 2)
      @item_pool.update!(reservation_policy: tents)
      other_pool = create(:item_pool, :unnumbered, unnumbered_count: 5, reservation_policy: tents)
      reservation = create(:reservation, member: @member)
      create(:reservation_hold, reservation:, item_pool: other_pool, quantity: 1)
      post account_current_reservation_url(reservation_id: reservation.id)

      get item_pool_url(@item_pool)
      assert_select "input[name='reservation_hold[quantity]'][max='1']"
      assert_match "You can reserve up to 1 item", response.body

      reservation.reservation_holds.find_by(item_pool: other_pool).update!(quantity: 2)
      get item_pool_url(@item_pool)
      assert_select "input[name='reservation_hold[quantity]']", count: 0
      assert_match "You can't add any more of this type of item to your current reservation.", response.body
      assert_select "a[href=?]", new_account_reservation_path(item_pool_id: @item_pool.id), text: "Create a New Reservation"
    end
  end

  module Reservations
    # Changing items from a reservation's own page
    class ReservationHoldsControllerTest < ActionDispatch::IntegrationTest
      include Devise::Test::IntegrationHelpers

      setup do
        @member = create(:verified_member_with_membership)
        sign_in @member.user
        @item_pool = create(:item_pool, :unnumbered, unnumbered_count: 5)
      end

      test "changes items on a pending reservation" do
        reservation = create(:reservation, member: @member)
        hold = create(:reservation_hold, reservation:, item_pool: @item_pool, quantity: 1)

        patch account_reservation_reservation_hold_url(reservation, hold), params: {reservation_hold: {quantity: 3}}, as: :turbo_stream

        assert_equal 3, hold.reload.quantity
      end

      test "doesn't add, change, or remove items on a submitted reservation" do
        reservation = create(:reservation, member: @member)
        hold = create(:reservation_hold, reservation:, item_pool: @item_pool, quantity: 1)
        reservation.update!(status: "requested")

        assert_no_difference("ReservationHold.count") do
          post account_reservation_reservation_holds_url(reservation), params: {reservation_hold: {item_pool_id: create(:item_pool, :unnumbered, unnumbered_count: 5).id, quantity: 1}}
        end
        assert_redirected_to account_reservation_url(reservation)
        assert_equal "This reservation has already been submitted, so its items can't be changed.", flash[:error]

        patch account_reservation_reservation_hold_url(reservation, hold), params: {reservation_hold: {quantity: 3}}
        assert_equal 1, hold.reload.quantity

        assert_no_difference("ReservationHold.count") do
          delete account_reservation_reservation_hold_url(reservation, hold)
        end
      end

      test "can't change items on another member's reservation" do
        reservation = create(:reservation, member: create(:verified_member_with_membership))

        assert_no_difference("ReservationHold.count") do
          post account_reservation_reservation_holds_url(reservation), params: {reservation_hold: {item_pool_id: @item_pool.id, quantity: 1}}
        end
        assert_response :not_found
      end
    end
  end
end
