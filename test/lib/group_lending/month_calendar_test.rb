require "test_helper"

module GroupLending
  class MonthCalendarTest < ActiveSupport::TestCase
    test "shows the month containing today by default" do
      calendar = MonthCalendar.new({}, Date.new(2026, 12, 9))

      assert_equal "December 2026", calendar.title
      assert_equal Date.new(2026, 11, 29), calendar.first_date
      assert_equal Date.new(2027, 1, 2), calendar.last_date
    end

    test "shows another month while still knowing today" do
      calendar = MonthCalendar.new({Date.new(2027, 2, 3) => 4}, Date.new(2026, 12, 9), month: Date.new(2027, 2, 15))
      days = []
      calendar.each_day { |day| days << day }

      assert_equal "February 2027", calendar.title
      february = days.reject { |day| day.previous_month? || day.next_month? }
      assert_equal (Date.new(2027, 2, 1)..Date.new(2027, 2, 28)).to_a, february.map(&:date)
      assert_equal 4, february.find { |day| day.date == Date.new(2027, 2, 3) }.data
      refute days.any?(&:today?)
      refute days.any?(&:past?)
    end

    test "reads a month from a YYYY-MM param" do
      assert_equal Date.new(2027, 3, 1), MonthCalendar.month_from_param("2027-03")
      assert_nil MonthCalendar.month_from_param(nil)
      assert_nil MonthCalendar.month_from_param("March")
      assert_nil MonthCalendar.month_from_param("2027-03-01")
    end
  end
end
