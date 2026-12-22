// Markup for the reservation slot picker. <%- %> escapes its value; <%= %> inserts markup
// as is, so only use it for HTML built by these templates.
import template from 'lodash.template'
import { DAY_NAMES, calendarWindow, longDate, monthTitle, today } from './dates'

const NO_SLOTS_HTML =
  '<p class="text-gray">There are no pickup or drop-off times available right now.</p>'

const calendarTemplate = template(`
  <div class="calendar" role="group" aria-label="Choose pickup and drop-off days">
    <div class="calendar-nav navbar">
      <%= previousButton %>
      <div class="navbar-primary" aria-live="polite"><%- title %></div>
      <%= nextButton %>
    </div>
    <div class="calendar-container">
      <div class="calendar-header">
        <% dayNames.forEach(function (name) { %><div class="calendar-date"><%- name %></div><% }) %>
      </div>
      <div class="calendar-body"><%= days %></div>
    </div>
  </div>
  <div class="form-input-hint" aria-live="polite"><%- instructions %></div>
`)

const navButtonTemplate = template(`
  <button type="button" class="btn btn-action btn-link btn-lg" data-picker-action="month" data-step="<%- step %>"
    aria-label="<%- label %>" <%= enabled ? '' : 'disabled' %>><i class="icon <%- icon %>"></i></button>
`)

const BLANK_DAY_HTML = '<div class="calendar-date"></div>'

const dayTemplate = template(`
  <div class="<%- classes.join(' ') %>">
    <button type="button" class="<%- itemClasses.join(' ') %>" data-picker-action="day" data-date="<%- date %>"
      aria-label="<%- descriptions.join(', ') %>" aria-pressed="<%- chosen %>" <%= available ? '' : 'disabled' %>><%- dayNumber %></button>
  </div>
`)

const timesTemplate = template(`
  <% if (!date) { %>
    <p class="text-gray">Choose a <%- label %> day on the calendar.</p>
  <% } else { %>
    <div class="reservation-slot-times-date"><%- longDate(date) %></div>
    <div class="reservation-slot-times-buttons">
      <% slots.forEach(function (slot) { %>
        <button type="button" class="btn btn-sm <%- slot.selected ? 'btn-primary' : '' %>" data-picker-action="<%- action %>"
          data-slot-id="<%- slot.id %>" aria-pressed="<%- slot.selected %>" <%= slot.allowed ? '' : 'disabled' %>><%- slot.times %></button>
      <% }) %>
    </div>
  <% } %>
`)

// The calendar of days to choose from. pickupDate and dropoffDate are the days chosen so
// far, if any, and isAvailable(date) says whether a day has any slots.
export function calendarHtml({
  month,
  firstMonth,
  lastMonth,
  pickupDate,
  dropoffDate,
  isAvailable,
}) {
  if (!month) return NO_SLOTS_HTML

  const currentDay = today()
  const days = calendarWindow(month)
    .map((day) =>
      day
        ? dayHtml({
            ...day,
            today: currentDay,
            pickupDate,
            dropoffDate,
            isAvailable,
          })
        : BLANK_DAY_HTML
    )
    .join('')

  return calendarTemplate({
    title: monthTitle(month),
    previousButton: navButtonTemplate({
      step: -1,
      label: 'Previous month',
      icon: 'icon-arrow-left',
      enabled: month > firstMonth,
    }),
    nextButton: navButtonTemplate({
      step: 1,
      label: 'Next month',
      icon: 'icon-arrow-right',
      enabled: month < lastMonth,
    }),
    dayNames: DAY_NAMES,
    days,
    instructions: instructions(pickupDate, dropoffDate),
  })
}

// The time buttons for one chosen day. action is 'pickup' or 'dropoff'.
export function timesHtml({ action, date, slots, selected, isAllowed }) {
  return timesTemplate({
    action,
    label: action === 'pickup' ? 'pickup' : 'drop-off',
    date,
    longDate,
    slots: slots.map((slot) => ({
      id: slot.id,
      times: slot.times,
      selected: !!selected && selected.id === slot.id,
      allowed: isAllowed(slot),
    })),
  })
}

function dayHtml({
  date,
  dayNumber,
  today,
  pickupDate,
  dropoffDate,
  isAvailable,
}) {
  const classes = ['calendar-date']
  if (pickupDate && dropoffDate && date >= pickupDate && date <= dropoffDate) {
    classes.push('calendar-range')
    if (date === pickupDate) classes.push('range-start')
    if (date === dropoffDate) classes.push('range-end')
  }

  const itemClasses = ['date-item']
  if (date === today) itemClasses.push('date-today')
  const descriptions = [longDate(date)]
  if (date === pickupDate) descriptions.push('pickup day')
  if (date === dropoffDate) descriptions.push('drop-off day')
  const chosen = date === pickupDate || date === dropoffDate
  if (chosen) itemClasses.push('active')
  const available = isAvailable(date)
  if (!available) descriptions.push('no times available')

  return dayTemplate({
    classes,
    itemClasses,
    date,
    descriptions,
    chosen,
    available,
    dayNumber,
  })
}

function instructions(pickupDate, dropoffDate) {
  if (!pickupDate) return 'Choose your pickup day.'
  if (!dropoffDate) return 'Now choose your drop-off day.'
  return 'Choose a day to start over.'
}
