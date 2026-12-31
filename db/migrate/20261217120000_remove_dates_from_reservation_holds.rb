# A hold's dates are always its reservation's, so they're read from the reservation instead of
# being copied onto the hold, where they went stale when the reservation's dates changed
class RemoveDatesFromReservationHolds < ActiveRecord::Migration[8.1]
  def change
    remove_column :reservation_holds, :started_at, :datetime
    remove_column :reservation_holds, :ended_at, :datetime
  end
end
