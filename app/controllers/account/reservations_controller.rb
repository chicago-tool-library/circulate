module Account
  class ReservationsController < BaseController
    include Pagy::Backend

    before_action :require_camping_enrollment, only: %i[new create]
    before_action :set_reservation, only: %i[show edit update destroy]
    before_action :require_editable_reservation, only: %i[edit update]

    def index
      reservations_scope = current_member.reservations.includes(reservation_holds: :item_pool).upcoming
      @pagy, @reservations = pagy(reservations_scope, items: 50)
    end

    def past
      reservations_scope = current_member.reservations.includes(reservation_holds: :item_pool).past
      @pagy, @reservations = pagy(reservations_scope, items: 50)
      render :index
    end

    def show
    end

    def new
      @reservation = Reservation.new
      set_required_answers
      set_reservation_slots
    end

    def edit
      set_required_answers
      set_reservation_slots
    end

    def create
      @reservation = Reservation.new(reservation_params.merge(member_id: current_member.id))

      if @reservation.save
        session[:reservation_id] = @reservation.id
        if (item_pool = ItemPool.find_by(id: params[:item_pool_id].presence))
          redirect_to item_pool_path(item_pool), success: "Reservation was successfully created. You can add this item to it now."
        else
          redirect_to item_pools_path, success: "Reservation was successfully created. You can start adding items to it now."
        end
      else
        set_required_answers
        set_reservation_slots
        render :new, status: :unprocessable_content
      end
    end

    def update
      if @reservation.update(reservation_params)
        redirect_to account_reservation_url(@reservation), success: "Reservation was successfully updated."
      else
        set_required_answers
        set_reservation_slots
        render :edit, status: :unprocessable_content
      end
    end

    def destroy
      # Members can only delete reservations they're still putting together
      unless @reservation.manager.can?(:request)
        redirect_to account_reservation_url(@reservation), error: "This reservation has already been submitted and can't be deleted."
        return
      end

      Reservation.transaction do
        @reservation.reservation_holds.destroy_all
        @reservation.destroy!
      end
      session.delete(:reservation_id) if session[:reservation_id] == @reservation.id

      redirect_to account_reservations_url, success: "Reservation was successfully destroyed."
    end

    private

    def set_reservation
      @reservation = current_member.reservations.find(params[:id])
    end

    def require_editable_reservation
      unless @reservation.editable_by_member?
        redirect_to account_reservation_url(@reservation), error: "This reservation has already been submitted and can't be changed."
      end
    end

    def require_camping_enrollment
      redirect_to enrollment_program_url("camping"), status: :see_other if current_user.needs_camping_enrollment?
    end

    def set_required_answers
      # Using includes(:stem) on the reservation's required_answers causes ActiveRecord to clear out the values set via nested
      # attributes, so it's skipped here.
      @answers = @reservation.required_answers.presence || Question.all.order(:name).where(archived_at: nil).includes(:stem).map { |question| RequiredAnswer.new(reservation: @reservation, stem: question.stem) }
    end

    def reservation_params
      params.require(:reservation).permit(:name,
        :started_at,
        :ended_at,
        :pickup_event_id,
        :dropoff_event_id,
        required_answers_attributes: [:id, :stem_id, :value])
    end

    def set_reservation_slots
      events = Event.appointment_slots.upcoming.to_a + Event.where(id: [@reservation.pickup_event_id, @reservation.dropoff_event_id]).to_a

      @reservation_slots = events.group_by { |event| event.start.to_date }.map { |date, events|
        times = events.map { |event| [helpers.format_event_times(event), event.id] }
        [date.strftime("%A, %B %-d, %Y"), times]
      }
    end
  end
end
