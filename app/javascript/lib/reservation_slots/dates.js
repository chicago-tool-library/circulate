// Date math for the reservation slot picker. Days are kept as YYYY-MM-DD strings, which
// compare in date order; months are Dates set to the first of the month.

export const DAY_NAMES = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
export const DAYS_IN_WEEK = DAY_NAMES.length
// Always six weeks, so the calendar doesn't change height between months
export const WEEKS_IN_CALENDAR_WINDOW = 6
export const DAYS_IN_CALENDAR_WINDOW = WEEKS_IN_CALENDAR_WINDOW * DAYS_IN_WEEK

export function isoDate(date) {
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`
}

export function today() {
  return isoDate(new Date())
}

export function parseDate(iso) {
  const [year, month, day] = iso.split('-').map(Number)
  return new Date(year, month - 1, day)
}

export function startOfMonth(iso) {
  const date = parseDate(iso)
  return new Date(date.getFullYear(), date.getMonth(), 1)
}

export function addMonths(month, step) {
  return new Date(month.getFullYear(), month.getMonth() + step, 1)
}

export function longDate(iso) {
  return parseDate(iso).toLocaleDateString('en-US', {
    weekday: 'long',
    month: 'long',
    day: 'numeric',
    year: 'numeric',
  })
}

export function monthTitle(month) {
  return month.toLocaleDateString('en-US', { month: 'long', year: 'numeric' })
}

// The days shown on the calendar for a month, starting on the Sunday on or before the
// first. Days outside the month are null so they can be drawn as blank cells.
export function calendarWindow(month) {
  const day = new Date(month)
  day.setDate(day.getDate() - day.getDay())

  const days = []
  for (let i = 0; i < DAYS_IN_CALENDAR_WINDOW; i++) {
    days.push(
      day.getMonth() === month.getMonth()
        ? { date: isoDate(day), dayNumber: day.getDate() }
        : null
    )
    day.setDate(day.getDate() + 1)
  }
  return days
}

function pad(number) {
  return String(number).padStart(2, '0')
}
