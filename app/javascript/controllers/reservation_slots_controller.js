import { Controller } from '@hotwired/stimulus'

const DAY_NAMES = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']

// Dates are kept as YYYY-MM-DD strings, which compare in date order
function pad(number) {
  return String(number).padStart(2, '0')
}

function isoDate(date) {
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`
}

function parseDate(iso) {
  const [year, month, day] = iso.split('-').map(Number)
  return new Date(year, month - 1, day)
}

function startOfMonth(iso) {
  const date = parseDate(iso)
  return new Date(date.getFullYear(), date.getMonth(), 1)
}

function longDate(iso) {
  return parseDate(iso).toLocaleDateString('en-US', {
    weekday: 'long',
    month: 'long',
    day: 'numeric',
    year: 'numeric',
  })
}

function escapeHtml(text) {
  const div = document.createElement('div')
  div.textContent = text
  return div.innerHTML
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

    let focusSelector
    switch (button.dataset.pickerAction) {
      case 'month': {
        const step = Number(button.dataset.step)
        this.month = new Date(
          this.month.getFullYear(),
          this.month.getMonth() + step,
          1
        )
        focusSelector = `[data-picker-action="month"][data-step="${step}"]`
        break
      }
      case 'day':
        this.pickDay(button.dataset.date)
        focusSelector = `[data-date="${button.dataset.date}"]`
        break
      case 'pickup':
        this.choose(
          this.pickupSelectTarget,
          this.pickupSlots.find((slot) => slot.id === button.dataset.slotId)
        )
        focusSelector = `[data-picker-action="pickup"][data-slot-id="${button.dataset.slotId}"]`
        break
      case 'dropoff':
        this.choose(
          this.dropoffSelectTarget,
          this.dropoffSlots.find((slot) => slot.id === button.dataset.slotId)
        )
        focusSelector = `[data-picker-action="dropoff"][data-slot-id="${button.dataset.slotId}"]`
        break
      default:
        return
    }

    this.updateDropoff()
    this.render()
    const focusTarget = this.element.querySelector(focusSelector)
    if (focusTarget && !focusTarget.disabled) focusTarget.focus()
  }

  render() {
    this.renderCalendar()
    this.pickupTimes.innerHTML = this.renderTimes(
      'pickup',
      this.pickupDate,
      this.pickupDate ? this.pickupSlotsOn(this.pickupDate) : [],
      this.selectedPickup(),
      () => true
    )
    this.dropoffTimes.innerHTML = this.renderTimes(
      'dropoff',
      this.dropoffDate,
      this.dropoffSlots.filter((slot) => slot.date === this.dropoffDate),
      this.selectedDropoff(),
      (slot) => this.dropoffAllowed(slot)
    )
  }

  renderCalendar() {
    if (!this.month) {
      this.calendarTarget.innerHTML =
        '<p class="text-gray">There are no pickup or drop-off times available right now.</p>'
      return
    }

    let instructions
    if (!this.pickupDate) {
      instructions = 'Choose your pickup day.'
    } else if (!this.dropoffDate) {
      instructions = 'Now choose your drop-off day.'
    } else {
      instructions = 'Choose a day to start over.'
    }

    this.calendarTarget.innerHTML = `
      <div class="calendar" role="group" aria-label="Choose pickup and drop-off days">
        ${this.renderNav()}
        <div class="calendar-container">
          <div class="calendar-header">
            ${DAY_NAMES.map((name) => `<div class="calendar-date">${name}</div>`).join('')}
          </div>
          <div class="calendar-body">${this.renderDays()}</div>
        </div>
      </div>
      <div class="form-input-hint" aria-live="polite">${instructions}</div>
    `
  }

  renderNav() {
    const title = this.month.toLocaleDateString('en-US', {
      month: 'long',
      year: 'numeric',
    })
    const navButton = (step, label, icon, enabled) => `
      <button type="button" class="btn btn-action btn-link btn-lg" data-picker-action="month" data-step="${step}"
        aria-label="${label}" ${enabled ? '' : 'disabled'}><i class="icon ${icon}"></i></button>
    `
    return `
      <div class="calendar-nav navbar">
        ${navButton(-1, 'Previous month', 'icon-arrow-left', this.month > this.firstMonth)}
        <div class="navbar-primary" aria-live="polite">${title}</div>
        ${navButton(1, 'Next month', 'icon-arrow-right', this.month < this.lastMonth)}
      </div>
    `
  }

  renderDays() {
    const today = isoDate(new Date())
    const monthIndex = this.month.getMonth()
    const day = new Date(this.month)
    day.setDate(day.getDate() - day.getDay())

    const cells = []
    // Always six weeks, so the calendar doesn't change height between months
    for (let i = 0; i < 42; i++) {
      const date = isoDate(day)
      if (day.getMonth() !== monthIndex) {
        cells.push('<div class="calendar-date"></div>')
      } else {
        cells.push(this.renderDay(date, day.getDate(), today))
      }
      day.setDate(day.getDate() + 1)
    }
    return cells.join('')
  }

  renderDay(date, dayNumber, today) {
    const classes = ['calendar-date']
    if (
      this.pickupDate &&
      this.dropoffDate &&
      date >= this.pickupDate &&
      date <= this.dropoffDate
    ) {
      classes.push('calendar-range')
      if (date === this.pickupDate) classes.push('range-start')
      if (date === this.dropoffDate) classes.push('range-end')
    }

    const itemClasses = ['date-item']
    if (date === today) itemClasses.push('date-today')
    const descriptions = [longDate(date)]
    if (date === this.pickupDate) descriptions.push('pickup day')
    if (date === this.dropoffDate) descriptions.push('drop-off day')
    const chosen = date === this.pickupDate || date === this.dropoffDate
    if (chosen) itemClasses.push('active')
    const available = this.pickupSlotsOn(date).length > 0
    if (!available) descriptions.push('no times available')

    return `
      <div class="${classes.join(' ')}">
        <button type="button" class="${itemClasses.join(' ')}" data-picker-action="day" data-date="${date}"
          aria-label="${descriptions.join(', ')}" aria-pressed="${chosen}" ${available ? '' : 'disabled'}>${dayNumber}</button>
      </div>
    `
  }

  renderTimes(action, date, slots, selected, isAllowed) {
    const label = action === 'pickup' ? 'pickup' : 'drop-off'
    if (!date) {
      return `<p class="text-gray">Choose a ${label} day on the calendar.</p>`
    }

    const buttons = slots
      .map((slot) => {
        const isSelected = !!selected && selected.id === slot.id
        return `
          <button type="button" class="btn btn-sm ${isSelected ? 'btn-primary' : ''}" data-picker-action="${action}"
            data-slot-id="${slot.id}" aria-pressed="${isSelected}" ${isAllowed(slot) ? '' : 'disabled'}>${escapeHtml(slot.times)}</button>
        `
      })
      .join('')

    return `
      <div class="reservation-slot-times-date">${longDate(date)}</div>
      <div class="reservation-slot-times-buttons">${buttons}</div>
    `
  }
}
