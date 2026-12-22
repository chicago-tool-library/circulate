class AddMaximumItemsPerReservationToReservationPolicies < ActiveRecord::Migration[8.1]
  def change
    add_column :reservation_policies, :maximum_items_per_reservation, :integer, default: 0, null: false
  end
end
