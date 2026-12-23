class CreateDemographicResponses < ActiveRecord::Migration[8.1]
  def change
    create_table :demographic_responses do |t|
      t.references :library, null: false, foreign_key: true
      t.references :member, null: false, foreign_key: true, index: {unique: true}
      t.jsonb :answers, null: false, default: {}
      t.timestamps
    end
  end
end
