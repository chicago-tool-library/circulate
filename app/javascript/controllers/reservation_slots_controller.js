import { Controller } from '@hotwired/stimulus'
import { addMonths, startOfMonth } from '../lib/reservation_slots/dates'
import { calendarHtml, timesHtml } from '../lib/reservation_slots/markup'

// Replaces the pickup and drop-off slot selects on the member reservation form with one
// calendar where only days that have slots can be picked. The first day clicked is the
// pickup day and the second is the drop-off day; clicking again starts over. Each chosen
// day's times are shown as buttons where its select was. The selects stay in the form
// (hidden) and are what gets submitted.
export default class extends Controller {
  static targets = ['calendar', 'pickupSelect', 'dropoffSelect']

  connect() {
    this.pickupSlots = readSlots(this.pickupSelectTarget)
    this.dropoffSlots = readSlots(this.dropoffSelectTarget)

    const dates = this.pickupSlots.map((slot) => slot.date).sort()
    if (dates.length > 0) {
      this.firstMonth = startOfMonth(dates[0])
      this.lastMonth = startOfMonth(dates[dates.length - 1])
    }

    const pickup = this.selectedPickup()
    const dropoff = this.selectedDropoff()
    this.pickupDate = pickup ? pickup.date : null
    this.dropoffDate = pickup && dropoff ? dropoff.date : null
    this.month = this.pickupDate
      ? startOfMonth(this.pickupDate)
      : this.firstMonth

    this.pickupTimes = this.addTimesAfter(this.pickupSelectTarget, 'pickup')
    this.dropoffTimes = this.addTimesAfter(this.dropoffSelectTarget, 'drop-off')
    this.clickHandler = (event) => this.handleClick(event)
    this.element.addEventListener('click', this.clickHandler)

    this.updateDropoff()
    this.render()
  }

  // Put the selects back so Turbo doesn't cache a page with the picker already added
  disconnect() {
    this.element.removeEventListener('click', this.clickHandler)
    this.calendarTarget.innerHTML = ''
    this.pickupTimes.remove()
    this.dropoffTimes.remove()
    this.pickupSelectTarget.classList.remove('d-hide')
    this.dropoffSelectTarget.classList.remove('d-hide')
  }

  addTimesAfter(select, kind) {
    const times = document.createElement('div')
    times.className = 'reservation-slot-times'
    times.dataset.kind = kind
    select.insertAdjacentElement('afterend', times)
    select.classList.add('d-hide')
    return times
  }

  selectedPickup() {
    return this.pickupSlots.find(
      (slot) => slot.id === this.pickupSelectTarget.value
    )
  }

  selectedDropoff() {
    return this.dropoffSlots.find(
      (slot) => slot.id === this.dropoffSelectTarget.value
    )
  }

  choose(select, slot) {
    select.value = slot ? slot.id : ''
    select.dispatchEvent(new Event('change', { bubbles: true }))
  }

  // Reservations end on a later day than they start (Reservation#validate_reservation_dates)
  dropoffAllowed(slot) {
    return !!this.pickupDate && slot.date > this.pickupDate
  }

  pickupSlotsOn(date) {
    return this.pickupSlots.filter((slot) => slot.date === date)
  }

  allowedDropoffSlotsOn(date) {
    return this.dropoffSlots.filter(
      (slot) => slot.date === date && this.dropoffAllowed(slot)
    )
  }

  // Clears a drop-off that a new pickup has made impossible
  updateDropoff() {
    const dropoff = this.selectedDropoff()
    if (dropoff && !this.dropoffAllowed(dropoff)) {
      this.choose(this.dropoffSelectTarget, null)
    }
    if (
      this.dropoffDate &&
      this.allowedDropoffSlotsOn(this.dropoffDate).length === 0
    ) {
      this.dropoffDate = null
    }
  }

  pickDay(date) {
    const pickingDropoff = this.pickupDate && !this.dropoffDate
    if (pickingDropoff && this.allowedDropoffSlotsOn(date).length > 0) {
      this.dropoffDate = date
      const daySlots = this.allowedDropoffSlotsOn(date)
      if (daySlots.length === 1)
        this.choose(this.dropoffSelectTarget, daySlots[0])
      return
    }

    // Anything else, including the pickup day itself, starts over with a new pickup day
    this.dropoffDate = null
    this.choose(this.dropoffSelectTarget, null)
    const pickup = this.selectedPickup()
    if (date !== this.pickupDate || !pickup) {
      this.pickupDate = date
      const daySlots = this.pickupSlotsOn(date)
      this.choose(
        this.pickupSelectTarget,
        daySlots.length === 1 ? daySlots[0] : null
      )
    }
  }

  handleClick(event) {
    const button = event.target.closest('button[data-picker-action]')
    if (!button || button.disabled) return

    switch (button.dataset.pickerAction) {
      case 'month':
        return this.handleMonthClick(button)
      case 'day':
        return this.handleDayClick(button)
      case 'pickup':
        return this.handlePickupClick(button)
      case 'dropoff':
        return this.handleDropoffClick(button)
    }
  }

  handleMonthClick(button) {
    const step = Number(button.dataset.step)
    this.month = addMonths(this.month, step)
    this.refresh(`[data-picker-action="month"][data-step="${step}"]`)
  }

  handleDayClick(button) {
    const { date } = button.dataset
    this.pickDay(date)
    this.refresh(`[data-date="${date}"]`)
  }

  handlePickupClick(button) {
    const { slotId } = button.dataset
    this.choose(
      this.pickupSelectTarget,
      this.pickupSlots.find((slot) => slot.id === slotId)
    )
    this.refresh(`[data-picker-action="pickup"][data-slot-id="${slotId}"]`)
  }

  handleDropoffClick(button) {
    const { slotId } = button.dataset
    this.choose(
      this.dropoffSelectTarget,
      this.dropoffSlots.find((slot) => slot.id === slotId)
    )
    this.refresh(`[data-picker-action="dropoff"][data-slot-id="${slotId}"]`)
  }

  // Redraws the picker after a click, which replaces the clicked button, so focus is put
  // back on its replacement
  refresh(focusSelector) {
    this.updateDropoff()
    this.render()
    const focusTarget = this.element.querySelector(focusSelector)
    if (focusTarget && !focusTarget.disabled) focusTarget.focus()
  }

  render() {
    this.calendarTarget.innerHTML = calendarHtml({
      month: this.month,
      firstMonth: this.firstMonth,
      lastMonth: this.lastMonth,
      pickupDate: this.pickupDate,
      dropoffDate: this.dropoffDate,
      isAvailable: (date) => this.pickupSlotsOn(date).length > 0,
    })
    this.pickupTimes.innerHTML = timesHtml({
      action: 'pickup',
      date: this.pickupDate,
      slots: this.pickupDate ? this.pickupSlotsOn(this.pickupDate) : [],
      selected: this.selectedPickup(),
      isAllowed: () => true,
    })
    this.dropoffTimes.innerHTML = timesHtml({
      action: 'dropoff',
      date: this.dropoffDate,
      slots: this.dropoffSlots.filter((slot) => slot.date === this.dropoffDate),
      selected: this.selectedDropoff(),
      isAllowed: (slot) => this.dropoffAllowed(slot),
    })
  }
}

function readSlots(select) {
  return Array.from(select.querySelectorAll('option[data-date]')).map(
    (option) => ({
      id: option.value,
      date: option.dataset.date,
      start: Number(option.dataset.start),
      times: option.textContent,
    })
  )
}
