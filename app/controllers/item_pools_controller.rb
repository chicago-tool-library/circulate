class ItemPoolsController < ApplicationController
  include Pagy::Backend

  before_action :set_item_pool, only: :show

  def index
    item_pool_scope = ItemPool.all

    if params[:category]
      @category = CategoryNode.where(id: params[:category]).first
      redirect_to(items_path, error: "Category not found") && return unless @category

      item_pool_scope = @category.item_pools
    end

    item_pool_scope = item_pool_scope.includes(:categories).with_attached_image.order("name ASC")

    @pagy, @item_pools = pagy(item_pool_scope)
    @categories = CategoryNode.with_item_pools
  end

  def show
    if current_reservation
      @reservation_hold = current_reservation.hold_for_item_pool(@item_pool) || current_reservation.reservation_holds.new(item_pool: @item_pool)
    end
    @upcoming_reservations = current_member.reservations.upcoming if current_member
    set_availability_calendar
  end

  private

  # Members can look at availability from this month up to a year ahead
  def set_availability_calendar
    this_month = Time.zone.today.beginning_of_month
    @last_calendar_month = this_month + 11.months
    month = Date.strptime(params[:month], "%Y-%m") if params[:month].to_s.match?(/\A\d{4}-\d{2}\z/)
    @calendar_month = (month || this_month).clamp(this_month, @last_calendar_month)

    calendar = GroupLending::MonthCalendar.new({}, month: @calendar_month)
    # Past days aren't shown, so there's no need to look them up
    first_date = [calendar.first_date, Time.zone.today].max
    @availability_calendar = GroupLending::MonthCalendar.new(@item_pool.available_by_date(first_date, calendar.last_date), month: @calendar_month)
  end

  def set_item_pool
    @item_pool = ItemPool.find(params[:id])
  end
end
