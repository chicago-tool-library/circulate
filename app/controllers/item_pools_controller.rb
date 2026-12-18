class ItemPoolsController < ApplicationController
  include Pagy::Backend

  before_action :set_item_pool, only: :show

  def index
    @filter_params = params.permit(:category, :available).to_h.compact_blank.symbolize_keys
    # The available filter is on unless it has been turned off, so only "off" is kept in links
    @filter_available = @filter_params[:available] != "0"
    @filter_params.delete(:available) if @filter_available
    item_pool_scope = ItemPool.all

    if params[:category]
      @category = CategoryNode.where(id: params[:category]).first
      redirect_to(items_path, error: "Category not found") && return unless @category

      item_pool_scope = @category.item_pools
    end

    # Only offered while building a reservation, since that's what sets the dates
    if @filter_available && current_reservation
      @available_for_reservation = current_reservation
      item_pool_scope = item_pool_scope.where(id: ItemPool.ids_available_for_reservation(current_reservation))
    end

    item_pool_scope = item_pool_scope.includes(:categories, :reservable_items).with_attached_image.order("name ASC")

    @pagy, @item_pools = pagy(item_pool_scope)
    @categories = CategoryNode.with_item_pools
  end

  def show
    if current_reservation
      @reservation_hold = current_reservation.hold_for_item_pool(@item_pool) || current_reservation.reservation_holds.new(item_pool: @item_pool)
      set_reservable_quantity
    end
    # Staff accounts can be signed in without a member record, so they have no reservations
    @upcoming_reservations = current_member ? current_member.reservations.upcoming : Reservation.none
    set_availability_calendar
  end

  private

  # How many of this item the current reservation can hold: as many as are free for its dates, but
  # no more than the item limits allow, so members find out while they're adding items rather than
  # when staff review them. @at_item_limit is set when an item limit is what holds it back.
  def set_reservable_quantity
    available = @item_pool.max_reservable_for_reservation(current_reservation)
    allowed = ReservationItemLimits.new(current_reservation).maximum_for(@item_pool)

    @reservable_quantity = [available, allowed].min
    @at_item_limit = allowed < available
  end

  # Members can look at availability from this month up to a year ahead
  def set_availability_calendar
    this_month = Time.zone.today.beginning_of_month
    @last_calendar_month = this_month + 11.months
    month = GroupLending::MonthCalendar.month_from_param(params[:month])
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
