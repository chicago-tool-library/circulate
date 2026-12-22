module GroupLending
  class MonthCalendar
    attr_reader :first_date
    attr_reader :last_date
    attr_reader :month

    # The month named by a "YYYY-MM" param, or nil when it's missing or malformed
    def self.month_from_param(param)
      Date.strptime(param, "%Y-%m") if param.to_s.match?(/\A\d{4}-\d{2}\z/)
    end

    # month is the month to show, which defaults to the one containing today
    def initialize(date_to_data_map, today = nil, month: nil)
      @date_to_data_map = date_to_data_map
      @today = today || Time.zone.now.to_date
      @month = (month || @today).beginning_of_month
      @first_date = @month.beginning_of_week(:sunday)
      @last_date = @month.end_of_month.end_of_week(:sunday)
    end

    def title
      @month.strftime("%B %Y")
    end

    def each_day(&block)
      date = @first_date
      loop do
        break if date > @last_date
        state = if date > @month.end_of_month
          :next
        elsif date < @month
          :previous
        end
        yield Day.new(date, @today, state, @date_to_data_map[date])
        date += 1.day
      end
    end
  end
end
