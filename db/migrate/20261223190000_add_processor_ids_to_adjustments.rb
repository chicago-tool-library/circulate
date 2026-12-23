class AddProcessorIdsToAdjustments < ActiveRecord::Migration[8.1]
  def up
    add_enum_value :adjustment_source, "stripe"

    # Unique so one charge or one counter sale can never be recorded twice.
    # square_transaction_id stays as is: it holds the order id of online checkouts.
    add_column :adjustments, :stripe_payment_intent_id, :string
    add_column :adjustments, :square_payment_id, :string
    add_index :adjustments, :stripe_payment_intent_id, unique: true
    add_index :adjustments, :square_payment_id, unique: true
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Postgres can't remove enum values"
  end
end
