class ReservationMailer < ApplicationMailer
  helper :reservations, :item_pools

  def reservation_requested
    @reservation = params[:reservation]
    @library = @reservation.library
    @reservation_holds = @reservation.reservation_holds.includes(:item_pool).sort_by { |hold| hold.item_pool.name }
    @item_quantity = @reservation_holds.sum(&:quantity)
    @usage_fee_total = @reservation_holds.sum(Money.new(0), &:usage_fee)
    @subject = member_subject
    mail(to: @reservation.member.email, subject: @subject)
  end

  def review_requested
    @reservation = params[:reservation]
    @library = @reservation.library
    @admins = User.where(library_id: @library.id).where(role: ["admin"]).pluck(:email)
    @subject = "Reservation ready for review"
    mail(to: @admins, subject: @subject)
  end

  def reviewed
    @reservation = params[:reservation]
    @library = @reservation.library
    @subject = member_subject
    mail(to: @reservation.member.email, subject: @subject)
  end

  private

  # e.g. "Your reservation for Jan 10: Waiting for staff approval"
  def member_subject
    "Your reservation for #{@reservation.started_at.to_fs(:short_date)}: #{@reservation.status_name}"
  end
end
