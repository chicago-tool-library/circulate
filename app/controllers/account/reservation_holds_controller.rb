module Account
  class ReservationHoldsController < BaseController
    rescue_from ActiveRecord::RecordNotFound, with: :reservation_not_found

    def create
      @reservation = current_member.reservations.find(reservation_hold_params[:reservation_id])
      @reservation_hold = @reservation.reservation_holds.new(reservation_hold_params)
      return if reservation_submitted?

      if @reservation_hold.save
        redirect_to item_pool_path(@reservation_hold.item_pool), success: "#{@reservation_hold.item_pool.name} was added to your reservation."
      else
        redirect_to item_pool_path(@reservation_hold.item_pool), error: "#{@reservation_hold.item_pool.name} could not be added: #{@reservation_hold.errors.full_messages.to_sentence}."
      end
    end

    def update
      @reservation_hold = current_member.reservation_holds.find(params[:id])
      return if reservation_submitted?

      if @reservation_hold.update(reservation_hold_update_params)
        redirect_to item_pool_path(@reservation_hold.item_pool), success: "#{@reservation_hold.item_pool.name} reservation hold was updated."
      else
        redirect_to item_pool_path(@reservation_hold.item_pool), error: "#{@reservation_hold.item_pool.name} reservation hold could not be updated: #{@reservation_hold.errors.full_messages.to_sentence}."
      end
    end

    def destroy
      @reservation_hold = current_member.reservation_holds.find(params[:id])
      return if reservation_submitted?

      if @reservation_hold.destroy
        redirect_to item_pool_path(@reservation_hold.item_pool), success: "#{@reservation_hold.item_pool.name} reservation hold was removed."
      else
        redirect_to item_pool_path(@reservation_hold.item_pool), error: "#{@reservation_hold.item_pool.name} reservation hold could not be removed."
      end
    end

    private

    def reservation_hold_params
      params.require(:reservation_hold).permit(:item_pool_id, :reservation_id, :quantity)
    end

    # Only the quantity can change, so a hold can't be moved onto another reservation or item pool,
    # which would skip the checks on the hold's own reservation
    def reservation_hold_update_params
      params.require(:reservation_hold).permit(:quantity)
    end

    # Members can only change the items on a reservation until they submit it. Redirects and returns
    # true when the hold's reservation has been submitted.
    def reservation_submitted?
      return false if @reservation_hold.reservation.editable_by_member?

      redirect_to item_pool_path(@reservation_hold.item_pool), error: "#{@reservation_hold.reservation.name} has already been submitted, so its items can't be changed."
      true
    end

    def reservation_not_found
      redirect_back_or_to account_reservations_url, error: "Reservation not found."
    end
  end
end
