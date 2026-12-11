require "application_system_test_case"

class AdminReservationsTest < ApplicationSystemTestCase
  include ReservationsHelper

  setup do
    sign_in_as_admin
    @member = create(:complete_member)
    @attributes = attributes_for(:reservation, started_at: 3.days.from_now.at_noon, ended_at: 10.days.from_now.at_noon).slice(:name, :started_at, :ended_at)
  end

  def formatted_date_only(datetime)
    datetime.to_fs(:month_day_year).sub(/\d\d:\d\d/, "")
  end

  def date_input_format(datetime)
    datetime.strftime("%Y-%m-%d")
  end

  def select_first_available_pickup_event
    first_optgroup = find("#reservation_pickup_event_id optgroup", match: :first)
    first_optgroup.find("option", match: :first).select_option
    first_optgroup.text
  end

  def select_last_available_dropoff_event
    all_optgroups = all("#reservation_dropoff_event_id optgroup")
    last_optgroup = all_optgroups.last
    last_optgroup.all("option").last.select_option
    last_optgroup.text
  end

  def create_events
    base_time = 2.days.from_now.at_noon
    [
      create(:event, calendar_id: Event.appointment_slot_calendar_id, start: base_time, finish: base_time + 1.hour),
      create(:event, calendar_id: Event.appointment_slot_calendar_id, start: base_time + 2.days + 2.hours, finish: base_time + 2.days + 3.hours)
    ]
  end

  def assert_hold_quantity(item_pool, quantity)
    within "tr", text: item_pool.name do
      assert_text quantity
    end
  end

  test "visiting the index" do
    Time.use_zone("America/Chicago") do
      reservations = [
        create(:reservation, :requested, started_at: 3.days.ago, ended_at: 3.days.from_now, member: @member),
        create(:reservation, :approved, started_at: 2.days.ago, ended_at: 2.days.from_now, member: @member),
        create(:reservation, :rejected, started_at: 4.days.ago, ended_at: 4.days.from_now, member: @member)
      ]

      visit admin_reservations_url

      reservations.each do |reservation|
        assert_text reservation.name
        assert_text reservation.status
        assert_text formatted_date_only(reservation.started_at)
        assert_text formatted_date_only(reservation.ended_at)
      end
    end
  end

  test "viewing a reservation" do
    Time.use_zone("America/Chicago") do
      pickup_event, dropoff_event = create_events
      reservation = create(:reservation, started_at: 3.days.ago, ended_at: 3.days.from_now, pickup_event:, dropoff_event:)

      visit admin_reservation_url(reservation)

      assert_text reservation.name
      assert_text reservation.status
      assert_text formatted_date_only(reservation.started_at)
      assert_text formatted_date_only(reservation.ended_at)
      assert_text format_reservation_event(pickup_event)
      assert_text format_reservation_event(dropoff_event)
    end
  end

  test "viewing a reservation's review notes after review" do
    reservation = create(:reservation, :approved)

    visit admin_reservation_url(reservation)
    click_on "Review Message"

    assert_text reservation.notes
  end

  test "viewing a reservation's review notes before review" do
    reservation = create(:reservation, notes: "")
    visit admin_reservation_url(reservation)

    refute_text "Review Message"
  end

  test "creating a reservation successfully" do
    first_event, last_event = create_events

    visit new_admin_reservation_path

    fill_in "Name", with: @attributes[:name]
    find("#start-date-field").set(date_input_format(@attributes[:started_at]))
    find("#end-date-field").set(date_input_format(@attributes[:ended_at]))

    fill_in "Member ID", with: @member.id

    select_first_available_pickup_event
    select_last_available_dropoff_event

    assert_difference("Reservation.count", 1) do
      click_on "Create Reservation"
      assert_text "Reservation was successfully created"
    end

    reservation = Reservation.last!

    assert_equal @attributes[:name], reservation.name
    assert_equal @member.id, reservation.member_id
    assert_equal first_event, reservation.pickup_event
    assert_equal last_event, reservation.dropoff_event
  end

  test "creating a reservation with errors" do
    visit new_admin_reservation_path
    fill_in "Name", with: ""

    assert_difference("Reservation.count", 0) do
      click_on "Create Reservation"
      assert_text "can't be blank"
    end
  end

  test "updating a reservation successfully" do
    reservation = create(:reservation)

    visit admin_reservation_path(reservation)
    click_on "Edit"

    fill_in "Name", with: @attributes[:name]

    assert_difference("Reservation.count", 0) do
      click_on "Update Reservation"
      assert_text "Reservation was successfully updated"
    end

    reservation.reload

    assert_equal admin_reservation_path(reservation), current_path
    assert_equal @attributes[:name], reservation.name
  end

  test "updating a reservation with errors" do
    reservation = create(:reservation)
    visit admin_reservation_path(reservation)
    click_on "Edit"

    fill_in "Name", with: ""

    assert_difference("Reservation.count", 0) do
      click_on "Update Reservation"
      assert_text "can't be blank"
    end

    reservation.reload

    refute_equal @attributes[:name], reservation.name
  end

  test "the dropdown for pickup/dropoff events includes old events if already associated" do
    old_pickup_event = create(:event, calendar_id: Event.appointment_slot_calendar_id, start: 3.days.ago, finish: 3.days.ago + 1.hour)
    old_dropoff_event = create(:event, calendar_id: Event.appointment_slot_calendar_id, start: 2.days.ago, finish: 2.days.ago + 1.hour)
    reservation = create(:reservation, pickup_event: old_pickup_event, dropoff_event: old_dropoff_event)

    visit admin_reservation_path(reservation)
    click_on "Edit"

    assert_selector "option[value='#{old_pickup_event.id}']"
    assert_selector "option[value='#{old_dropoff_event.id}']"
  end

  test "destroying a reservation" do
    reservation = create(:reservation)
    visit edit_admin_reservation_path(reservation)

    assert_difference("Reservation.count", -1) do
      find("summary", text: "destroy this reservation?").click
      accept_confirm do
        click_on("destroy reservation")
      end
      assert_text "Reservation was successfully destroyed."
    end
  end

  test "adding items to a reservation" do
    hammer_pool = create(:item_pool, name: "Hammer")
    create(:reservable_item, item_pool: hammer_pool)

    drill_pool = create(:item_pool, name: "Drill")
    create(:reservable_item, item_pool: drill_pool)

    reservation = create(:reservation)
    visit admin_reservation_path(reservation)

    # add Hammer to reservation
    click_on "Add Item"
    assert_text "Hammer"
    within_dom_id(hammer_pool) do
      click_on "Add"
    end

    assert_active_tab "Reservation"
    assert_text "Hammer"

    reservation.reload
    assert_equal 1, reservation.reservation_holds.size
    assert_equal hammer_pool, reservation.reservation_holds[0].item_pool
    assert_equal 1, reservation.reservation_holds[0].quantity
  end

  test "editing the quantity on a reservation" do
    hammer_pool = create(:item_pool, name: "Hammer")
    create(:reservable_item, item_pool: hammer_pool)
    create(:reservable_item, item_pool: hammer_pool)

    reservation = create(:reservation)
    hammer_reservation_hold = create(:reservation_hold, reservation: reservation, item_pool: hammer_pool)
    visit admin_reservation_path(reservation)

    within "table" do
      click_on "Edit"
      fill_in "Quantity", with: 2
      click_on "Update"
    end

    refute_selector "table form"
    assert_text "Hammer"
    assert_text "2"

    hammer_reservation_hold.reload
    assert_equal 2, hammer_reservation_hold.quantity
  end

  test "adding and removing items from a pickup" do
    hammer_pool = create(:item_pool, name: "Hammer")
    hammer = create(:reservable_item, item_pool: hammer_pool)

    reservation = create(:reservation, :building)
    create(:reservation_hold, reservation: reservation, item_pool: hammer_pool)
    visit admin_reservation_loans_path(reservation)

    assert_active_tab "Items"
    fill_in "Item Number", with: hammer.number
    click_on "Add Item"

    assert_hold_quantity hammer_pool, "1/1"
    assert_text "All requirements satisfied"
    assert_text hammer.item_pool.name

    click_on "Remove"
    assert_hold_quantity hammer_pool, "0/1"
    refute_text "All requirements satisfied"
    assert_text hammer.item_pool.name
  end

  test "adding unreserved items to a pickup and then removing them" do
    hammer_pool = create(:item_pool, name: "Hammer")
    hammer = create(:reservable_item, item_pool: hammer_pool)

    reservation = create(:reservation, :building)
    visit admin_reservation_loans_path(reservation)

    2.times do # do this twice to ensure that the form continues to work after handling an error
      assert_no_difference "PendingReservationItem.count" do
        assert_difference "PendingReservationItem.count", 1 do
          assert_active_tab "Items"
          fill_in "Item Number", with: hammer.number
          click_on "Add Item"

          assert_text "1 item scanned that did not match the reservation"
          assert_selector "button", text: "Add Item"
        end

        click_on "Remove"
        refute_text "1 item scanned that did not match the reservation"
      end
    end
  end

  test "adding unreserved items to a pickup and merging a new item into the reservation" do
    hammer_pool = create(:item_pool, name: "Hammer")
    hammer = create(:reservable_item, item_pool: hammer_pool)

    reservation = create(:reservation, :building)
    visit admin_reservation_loans_path(reservation)

    assert_difference -> { reservation.reservation_holds.count } => 1,
      -> { reservation.pending_reservation_items.count } => 0 do
      assert_active_tab "Items"
      fill_in "Item Number", with: hammer.number
      click_on "Add Item"

      assert_text "1 item scanned that did not match the reservation"

      click_on "Add to Reservation"

      refute_text "1 item scanned that did not match the reservation"
      assert_hold_quantity hammer_pool, "1/1"
    end
  end

  test "returning items" do
    hammer_pool = create(:item_pool, name: "Hammer")
    hammer = create(:reservable_item, item_pool: hammer_pool)
    glove_pool = create(:item_pool, name: "Gloves", uniquely_numbered: false, unnumbered_count: 10)

    reservation = create(:reservation, :borrowed)

    hammer_hold = create(:reservation_hold, item_pool: hammer_pool, reservation:)
    hammer_loan = reservation.reservation_loans.create!(reservation_hold: hammer_hold, reservable_item: hammer)
    glove_hold = create(:reservation_hold, item_pool: glove_pool, quantity: 2, reservation:)
    glove_loan = reservation.reservation_loans.create!(reservation_hold: glove_hold, quantity: 2)

    visit admin_reservation_loans_path(reservation)

    within_dom_id(hammer_loan) do
      refute_text "returned"
    end

    # return hammer
    fill_in "Item Number", with: hammer.number
    click_on "Return Item"

    within_dom_id(hammer_loan) do
      assert_text "returned"
    end

    # return gloves
    within_dom_id(glove_loan) do
      refute_text "returned"
      click_on "Return all"
      assert_text "returned"
    end

    assert hammer_loan.reload.checked_in_at
    assert glove_loan.reload.checked_in_at
  end

  test "completing check-in after returning all items" do
    hammer_pool = create(:item_pool, name: "Hammer", usage_fee: 7)
    hammer = create(:reservable_item, item_pool: hammer_pool)

    reservation = create(:reservation, :borrowed)
    hammer_hold = create(:reservation_hold, item_pool: hammer_pool, reservation:)
    reservation.reservation_loans.create!(reservation_hold: hammer_hold, reservable_item: hammer, checked_out_at: Time.current)

    visit admin_reservation_loans_path(reservation)
    refute_button "Complete Check-in"

    fill_in "Item Number", with: hammer.number
    click_on "Return Item"

    within "#pickup-status" do
      assert_text "All items returned."
      click_on "Complete Check-in"
    end

    assert_text "Reservation was successfully updated."
    assert_equal "returned", reservation.reload.status
    assert_equal Money.new(-7_00), reservation.adjustments.usage_fee.sole.amount
    refute_field "Item Number"
    refute_button "Undo return"
  end

  test "marking a reservation with missing items as unresolved and resolving it" do
    hammer_pool = create(:item_pool, name: "Hammer")
    hammer = create(:reservable_item, item_pool: hammer_pool)

    reservation = create(:reservation, :borrowed)
    hammer_hold = create(:reservation_hold, item_pool: hammer_pool, reservation:)
    reservation.reservation_loans.create!(reservation_hold: hammer_hold, reservable_item: hammer, checked_out_at: Time.current)

    visit admin_reservation_loans_path(reservation)

    accept_confirm { click_on "Mark Unresolved" }
    assert_text "Reservation was successfully updated."
    assert_equal "unresolved", reservation.reload.status

    accept_confirm { click_on "Resolve" }
    assert_text "Reservation was successfully updated."
    assert_equal "returned", reservation.reload.status
  end

  test "viewing usage fees for a reservation" do
    tent_pool = create(:item_pool, :unnumbered, name: "Tent", unnumbered_count: 5, usage_fee: 10)
    stove_pool = create(:item_pool, :unnumbered, name: "Stove", unnumbered_count: 5)
    reservation = create(:reservation)
    tent_hold = create(:reservation_hold, reservation:, item_pool: tent_pool, quantity: 2)
    create(:reservation_hold, reservation:, item_pool: stove_pool, quantity: 1)

    visit admin_reservation_path(reservation)

    within_dom_id(tent_hold) { assert_selector "td", exact_text: "$20.00" }
    assert_totals quantity: "3", fees: "$20.00"

    within_dom_id(tent_hold) do
      click_on "Edit"
      fill_in "Quantity", with: 3
      click_on "Update"
    end

    within_dom_id(tent_hold) { assert_selector "td", exact_text: "$30.00" }
    assert_totals quantity: "4", fees: "$30.00"

    within_dom_id(tent_hold) do
      click_on "Edit"
      click_on "Remove"
    end

    refute_selector "##{dom_id(tent_hold)}"
    assert_totals quantity: "1", fees: "$0.00"
  end

  def assert_totals(quantity:, fees:)
    within "#reservation_holds_totals" do
      assert_selector "th:nth-child(2)", exact_text: quantity
      assert_selector "th:nth-child(3)", exact_text: fees
    end
  end
end
