module Admin
  module ItemPools
    class AvailabilitiesController < BaseController
      def show
        availability_by_date = @item_pool.availability_by_date(Time.current.beginning_of_month, Time.current.end_of_month)
        @month_calendar = GroupLending::MonthCalendar.new(availability_by_date)
      end
    end
  end
end
