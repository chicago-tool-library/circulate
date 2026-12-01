module Account
  class CurrentReservationsController < BaseController
    def create
      @reservation = current_member.reservations.find(params[:reservation_id])
      unless @reservation.editable_by_member?
        redirect_back_or_to account_reservation_path(@reservation), error: "#{@reservation.name} has already been submitted, so items can't be added to it."
        return
      end

      session[:reservation_id] = @reservation.id
      if params[:item_pool_id]
        redirect_to item_pool_path(params[:item_pool_id]), success: "Switched to selected reservation."
      else
        redirect_to item_pools_path, success: "Switched to selected reservation."
      end
    end

    def destroy
      session.delete(:reservation_id)
      redirect_back_or_to item_pools_path
    end
  end
end
