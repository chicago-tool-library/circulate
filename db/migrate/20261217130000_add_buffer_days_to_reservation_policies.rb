class AddBufferDaysToReservationPolicies < ActiveRecord::Migration[8.1]
  def change
    add_column :reservation_policies, :buffer_days, :integer, default: 0, null: false
  end
end
