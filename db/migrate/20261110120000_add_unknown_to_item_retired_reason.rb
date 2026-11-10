class AddUnknownToItemRetiredReason < ActiveRecord::Migration[8.0]
  def up
    add_enum_value :item_retired_reason, "unknown"
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
