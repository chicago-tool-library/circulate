# Drives the calendar members use to choose a reservation's pickup and drop-off slots
module ReservationSlotPickerHelpers
  def select_first_available_pickup_event
    within(reservation_slot_calendar) { find("button.date-item:not([disabled])", match: :first).click }
    within(reservation_slot_times("pickup")) { find("button[data-slot-id]:not([disabled])", match: :first).click }
  end

  def select_last_available_dropoff_event
    within(reservation_slot_calendar) do
      find("[data-step='1']").click while has_css?("[data-step='1']:not([disabled])", wait: 0)
      all("button.date-item:not([disabled])").last.click
    end
    within(reservation_slot_times("drop-off")) { all("button[data-slot-id]:not([disabled])").last.click }
  end

  def reservation_slot_calendar
    find("[role=group][aria-label='Choose pickup and drop-off days']")
  end

  def reservation_slot_times(kind)
    find(".reservation-slot-times[data-kind='#{kind}']")
  end
end
