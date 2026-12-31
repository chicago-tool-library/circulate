module Admin
  module ItemPools
    class AvailabilitiesController < BaseController
      # Staff can look at any month, past or future
      def show
        month = GroupLending::MonthCalendar.month_from_param(params[:month])
        calendar = GroupLending::MonthCalendar.new({}, month:)
        availability = @item_pool.availability_by_date(calendar.first_date.beginning_of_day, calendar.last_date.end_of_day)
        @month_calendar = GroupLending::MonthCalendar.new(availability, month:)
      end
    end
  end
end
