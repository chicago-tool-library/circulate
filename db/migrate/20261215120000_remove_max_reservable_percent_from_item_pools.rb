class RemoveMaxReservablePercentFromItemPools < ActiveRecord::Migration[8.1]
  def change
    remove_column :item_pools, :max_reservable_percent, :decimal, precision: 2, scale: 2
  end
end
