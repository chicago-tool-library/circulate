class CreateEnrollments < ActiveRecord::Migration[8.1]
  def change
    create_enum :enrollment_program, ["tools", "camping"]

    create_table :enrollments do |t|
      t.references :library, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true, index: false
      t.enum :program, enum_type: :enrollment_program, null: false
      t.datetime :orientation_completed_at
      t.datetime :completed_at
      t.timestamps

      t.index [:user_id, :program], unique: true
    end
  end
end
