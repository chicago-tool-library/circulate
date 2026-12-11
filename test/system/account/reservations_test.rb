require "application_system_test_case"
require "test_helpers/reservation_slot_picker_helpers"

module Account
  class ReservationsTest < ApplicationSystemTestCase
    include ReservationSlotPickerHelpers
    include ReservationsHelper

    setup do
      ActionMailer::Base.deliveries.clear

      @member = create(:verified_member_with_membership)
      @admin_user = create(:user, role: "admin", library: @member.library)
      @attributes = attributes_for(:reservation, started_at: 3.days.from_now.at_noon, ended_at: 10.days.from_now.at_noon).slice(:name, :started_at, :ended_at)

      login_as @member.user
    end

    def formatted_date_only(datetime)
      datetime.to_fs(:month_day_year).sub(/\d\d:\d\d/, "")
    end

    def date_input_format(datetime)
      datetime.strftime("%Y-%m-%d")
    end

    def create_events
      base_time = 2.days.from_now.at_noon
      [
        create(:event, calendar_id: Event.appointment_slot_calendar_id, start: base_time, finish: base_time + 1.hour),
        create(:event, calendar_id: Event.appointment_slot_calendar_id, start: base_time + 2.days + 2.hours, finish: base_time + 2.days + 3.hours)
      ]
    end

    test "visiting the index" do
      Time.use_zone("America/Chicago") do
        reservations = [
          create(:reservation, :requested, started_at: 3.days.ago, ended_at: 3.days.from_now, member: @member),
          create(:reservation, :approved, started_at: 2.days.ago, ended_at: 2.days.from_now, member: @member),
          create(:reservation, :rejected, started_at: 4.days.ago, ended_at: 4.days.from_now, member: @member)
        ]

        visit account_reservations_url

        reservations.each do |reservation|
          assert_text reservation.name
          assert_text reservation.status_name
          assert_text formatted_date_only(reservation.started_at)
          assert_text formatted_date_only(reservation.ended_at)
        end
      end
    end

    test "viewing a reservation" do
      Time.use_zone("America/Chicago") do
        reservation = create(:reservation, started_at: 3.days.ago.at_noon, ended_at: 3.days.from_now.at_noon, member: @member)

        visit account_reservation_url(reservation)

        assert_text reservation.name
        assert_text "Not yet submitted"
        assert_text Reservation::STATUS_DESCRIPTIONS["pending"]
        assert_text formatted_date_only(reservation.started_at)
        assert_text formatted_date_only(reservation.ended_at)
      end
    end

    test "creating a reservation successfully" do
      first_event, last_event = create_events

      visit new_account_reservation_path

      fill_in "Name", with: @attributes[:name]
      select_first_available_pickup_event
      select_last_available_dropoff_event

      assert_difference("Reservation.count", 1) do
        click_on "Continue to Add Items"
        assert_text @attributes[:name]
      end

      reservation = Reservation.last!

      assert_equal @attributes[:name], reservation.name
      assert_equal @member.id, reservation.member_id
      assert_equal first_event, reservation.pickup_event
      assert_equal last_event, reservation.dropoff_event
    end

    test "choosing pickup and drop-off slots from a calendar" do
      # Mid-month, so every slot is shown on the same calendar page
      pickup_day = Time.current.next_month.beginning_of_month + 9.days
      pickup_date = pickup_day.to_date.iso8601
      morning, noon, later = [
        pickup_day.change(hour: 10),
        pickup_day.change(hour: 12),
        pickup_day.change(hour: 12) + 3.days
      ].map { |start| create(:event, calendar_id: Event.appointment_slot_calendar_id, start:, finish: start + 1.hour) }
      later_date = later.start.to_date.iso8601

      visit new_account_reservation_path
      fill_in "Name", with: @attributes[:name]

      assert_text "Choose your pickup day."
      within(reservation_slot_times("pickup")) { assert_text "Choose a pickup day on the calendar." }
      within(reservation_slot_calendar) do
        assert_text pickup_day.strftime("%B %Y")
        # Only the two days with slots can be chosen
        assert_selector "button.date-item:not([disabled])", count: 2
        assert_selector "button.date-item[data-date='#{(pickup_day + 1.day).to_date.iso8601}'][disabled]"
        find("button.date-item[data-date='#{pickup_date}']").click
      end

      assert_text "Now choose your drop-off day."
      within(reservation_slot_times("pickup")) do
        assert_selector "button[data-slot-id]", count: 2
        find("button[data-slot-id='#{noon.id}']").click
        assert_selector "button[data-slot-id='#{noon.id}'][aria-pressed=true]"
      end

      # Reservations have to end on a later day, so clicking the pickup day again doesn't make it the drop-off day
      within(reservation_slot_calendar) { find("button.date-item[data-date='#{pickup_date}']").click }
      within(reservation_slot_times("drop-off")) { assert_text "Choose a drop-off day on the calendar." }
      within(reservation_slot_times("pickup")) { assert_selector "button[data-slot-id='#{noon.id}'][aria-pressed=true]" }

      # A day with only one slot picks it straight away
      within(reservation_slot_calendar) { find("button.date-item[data-date='#{later_date}']").click }
      within(reservation_slot_times("drop-off")) { assert_selector "button[data-slot-id='#{later.id}'][aria-pressed=true]" }
      within(reservation_slot_calendar) do
        assert_selector ".calendar-range.range-start button[data-date='#{pickup_date}']"
        assert_selector ".calendar-range.range-end button[data-date='#{later_date}']"
      end

      # Clicking again starts over from the pickup day, keeping its time when it's the same day
      assert_text "Choose a day to start over."
      within(reservation_slot_calendar) { find("button.date-item[data-date='#{pickup_date}']").click }
      within(reservation_slot_times("drop-off")) { assert_text "Choose a drop-off day on the calendar." }
      within(reservation_slot_times("pickup")) { assert_selector "button[data-slot-id='#{noon.id}'][aria-pressed=true]" }
      within(reservation_slot_calendar) { find("button.date-item[data-date='#{later_date}']").click }

      assert_difference("Reservation.count", 1) do
        click_on "Continue to Add Items"
        assert_text "Reservation was successfully created."
      end

      reservation = Reservation.last!
      assert_equal noon, reservation.pickup_event
      assert_equal later, reservation.dropoff_event

      # The saved slots are shown when editing
      visit edit_account_reservation_path(reservation)
      within(reservation_slot_calendar) do
        assert_selector "button.date-item.active[data-date='#{pickup_date}']"
        assert_selector "button.date-item.active[data-date='#{later_date}']"
      end
      within(reservation_slot_times("pickup")) do
        assert_selector "button[data-slot-id='#{noon.id}'][aria-pressed=true]"
        assert_selector "button[data-slot-id='#{morning.id}'][aria-pressed=false]"
      end
      within(reservation_slot_times("drop-off")) { assert_selector "button[data-slot-id='#{later.id}'][aria-pressed=true]" }
    end

    test "shows errors for pickup and drop-off when they aren't chosen" do
      create_events

      visit new_account_reservation_path
      fill_in "Name", with: @attributes[:name]

      assert_no_difference("Reservation.count") do
        click_on "Continue to Add Items"
        assert_text "Please correct the errors below!"
      end

      within(".form-group.has-error", text: "Pickup") do
        assert_selector ".form-input-hint", exact_text: "can't be blank"
      end
      within(".form-group.has-error", text: "Drop-off") do
        assert_selector ".form-input-hint", exact_text: "can't be blank"
      end
      # The calendar is still there to fix them with
      assert_text "Choose your pickup day."
    end

    test "creating a reservation from an item pool page adds the item and returns to that page" do
      create_events
      item_pool = create(:item_pool, :unnumbered, name: "Camping Tent", unnumbered_count: 3)

      visit item_pool_path(item_pool)
      click_on "Create a New Reservation"

      fill_in "Name", with: @attributes[:name]
      select_first_available_pickup_event
      select_last_available_dropoff_event

      assert_difference(["Reservation.count", "ReservationHold.count"], 1) do
        click_on "Continue to Add Items"
        assert_text "Reservation was successfully created and Camping Tent was added to it."
      end

      assert_current_path item_pool_path(item_pool)
      assert_text "You have reserved 1 of this item in your current reservation."
      assert_equal item_pool, Reservation.last!.reservation_holds.sole.item_pool
    end

    test "creating a reservation from an item pool page that isn't available returns to that page" do
      create_events
      item_pool = create(:item_pool, name: "Camping Tent")

      visit item_pool_path(item_pool)
      click_on "Create a New Reservation"

      fill_in "Name", with: ""
      click_on "Continue to Add Items"
      assert_text "can't be blank"

      fill_in "Name", with: @attributes[:name]
      select_first_available_pickup_event
      select_last_available_dropoff_event

      assert_difference("Reservation.count", 1) do
        click_on "Continue to Add Items"
        assert_text "Reservation was successfully created, but Camping Tent isn't available for its dates, so it wasn't added."
      end
      assert_equal 0, ReservationHold.count

      assert_current_path item_pool_path(item_pool)
      assert_text "Add to Reservation"
    end

    test "deleting a reservation from its edit page" do
      reservation = create(:reservation, member: @member)
      create(:reservation_hold, reservation:, item_pool: create(:reservable_item).item_pool)

      visit edit_account_reservation_path(reservation)
      find("summary", text: "destroy this reservation?").click

      assert_difference("Reservation.count", -1) do
        accept_confirm { click_on "destroy reservation" }
        assert_text "Reservation was successfully destroyed."
      end

      assert_current_path account_reservations_path
      refute ReservationHold.exists?(reservation_id: reservation.id)
    end

    test "viewing the fees for a reservation" do
      tent_pool = create(:item_pool, :unnumbered, name: "Tent", unnumbered_count: 5, usage_fee: 10)
      stove_pool = create(:item_pool, :unnumbered, name: "Stove", unnumbered_count: 5)
      reservation = create(:reservation, member: @member)
      tent_hold = create(:reservation_hold, reservation:, item_pool: tent_pool, quantity: 2)
      stove_hold = create(:reservation_hold, reservation:, item_pool: stove_pool, quantity: 1)

      visit account_reservation_path(reservation)

      within_dom_id(tent_hold) do
        assert_selector "small", exact_text: "$10.00 to borrow"
        assert_selector "td", exact_text: "$20.00"
      end
      within_dom_id(stove_hold) { assert_selector "td", exact_text: "Free" }
      assert_fee_totals quantity: "3", fees: "$20.00"

      within_dom_id(tent_hold) do
        click_on "Edit"
        fill_in "Quantity", with: 3
        click_on "Update"
      end
      within_dom_id(tent_hold) { assert_selector "td", exact_text: "$30.00" }
      assert_fee_totals quantity: "4", fees: "$30.00"

      within_dom_id(tent_hold) do
        click_on "Edit"
        click_on "Remove"
      end
      refute_selector "##{dom_id(tent_hold)}"
      assert_fee_totals quantity: "1", fees: "Free"
    end

    test "seeing the total fees before submitting a reservation" do
      tent_pool = create(:item_pool, :unnumbered, name: "Tent", unnumbered_count: 5, usage_fee: 10)
      reservation = create(:reservation, member: @member)
      create(:reservation_hold, reservation:, item_pool: tent_pool, quantity: 2)

      visit account_reservation_path(reservation)
      click_on "Submit Reservation"

      assert_button "Submit for Review"
      assert_fee_totals quantity: "2", fees: "$20.00", panel: false
    end

    test "seeing how partial periods are charged for an item" do
      item_pool = create(:item_pool, :unnumbered, name: "Canoe", unnumbered_count: 5, periodic_fee: 15, periodic_fee_period: 7)
      reservation = create(:reservation, member: @member)
      reservation_hold = create(:reservation_hold, reservation:, item_pool:, quantity: 1)

      visit account_reservation_path(reservation)

      within_dom_id(reservation_hold) do
        assert_selector "small", exact_text: "$15.00 per week, per item. A partial week is charged as a full week"
      end
    end

    # The submission page doesn't have the summary panel
    def assert_fee_totals(quantity:, fees:, panel: true)
      within "#reservation_holds_totals" do
        assert_selector "th:nth-child(2)", exact_text: quantity
        assert_selector "th:nth-child(3)", exact_text: fees
      end
      assert_selector "li[title=fees]", exact_text: fees if panel
    end

    test "creating a reservation with errors" do
      visit new_account_reservation_path
      fill_in "Name", with: ""

      assert_difference("Reservation.count", 0) do
        click_on "Continue to Add Items"
        assert_text "can't be blank"
      end
    end

    test "creating a reservation, adding items, and submitting it" do
      create_events
      hammer_pool = create(:item_pool, name: "Hammer")
      create(:reservable_item, item_pool: hammer_pool)

      visit new_account_reservation_path

      fill_in "Name", with: @attributes[:name]
      select_first_available_pickup_event
      select_last_available_dropoff_event

      click_on "Continue to Add Items"
      assert_text @attributes[:name]

      # add Hammer to reservation
      click_on "Hammer"
      click_on "Add"

      # item has been added
      assert_text "Hammer was added to your reservation"
      assert_text "You have reserved 1 of this item in your current reservation."

      reservation = Reservation.last!

      # TODO: replace this with assertions about the UI
      assert_equal 1, reservation.reservation_holds.count
      assert_equal hammer_pool, reservation.reservation_holds[0].item_pool
      assert_equal 1, reservation.reservation_holds[0].quantity

      click_on "Review and Submit"

      # on reservation page
      click_on "Submit Reservation"
      assert_text "We will review your reservation shortly."

      perform_enqueued_jobs do
        click_on "Submit for Review"
        assert_text "The reservation was submitted."
      end

      within("li.reservation-status-stat") do
        assert_text "Waiting for staff approval"
        assert_text Reservation::STATUS_DESCRIPTIONS["requested"]
      end

      assert_emails 2

      assert_delivered_email(to: @member.email, second_to_last: true) do |html, text, _, subject|
        assert_includes subject, "Waiting for staff approval"
        assert_includes text, "- Hammer x 1: Free"
      end

      assert_delivered_email(to: @admin_user.email) do |html, text|
        assert_includes html, "Reservation ready for review"
      end
    end
  end
end
