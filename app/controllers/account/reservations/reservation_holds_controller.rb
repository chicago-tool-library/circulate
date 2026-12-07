module Account
  module Reservations
    class ReservationHoldsController < BaseController
      before_action :set_reservation_hold, except: :create
      before_action :require_editable_reservation, except: :show

      def show
        render_turbo_response :show
      end

      def edit
        render_turbo_response :edit
      end

      def update
        if @reservation_hold.update(reservation_hold_params)
          render_turbo_response :show
        else
          render_turbo_response :edit
        end
      end

      def create
        @reservation_hold = @reservation.reservation_holds.new(reservation_hold_params)

        if @reservation_hold.save
          redirect_to account_reservation_path(@reservation), status: :see_other
        else
          render_turbo_response :create_error
        end
      end

      def destroy
        if @reservation_hold.destroy
          render_turbo_response :destroy
        else
          render_turbo_response :edit
        end
      end

      private

      # Members can only change the items on a reservation until they submit it
      def require_editable_reservation
        unless @reservation.editable_by_member?
          redirect_to account_reservation_path(@reservation), status: :see_other, error: "This reservation has already been submitted, so its items can't be changed."
        end
      end

      def set_reservation_hold
        @reservation_hold = @reservation.reservation_holds.find(params[:id])
      end

      def reservation_hold_params
        params.require(:reservation_hold).permit(:quantity, :item_pool_id)
      end
    end
  end
end
