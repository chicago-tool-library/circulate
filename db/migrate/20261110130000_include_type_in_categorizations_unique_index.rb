# Items and ItemPools are both categorized, so an Item and an ItemPool with the same id need to
# be able to share a category.
class IncludeTypeInCategorizationsUniqueIndex < ActiveRecord::Migration[8.0]
  def change
    remove_index :categorizations, [:category_id, :categorized_id], unique: true
    add_index :categorizations, [:category_id, :categorized_type, :categorized_id], unique: true,
      name: "index_categorizations_on_category_and_categorized"
  end
end
