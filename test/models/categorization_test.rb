require "test_helper"

class CategorizationTest < ActiveSupport::TestCase
  test "an item and an item pool with the same id can share a category" do
    category = create(:category)
    item = create(:item)
    item_pool = create(:item_pool)
    ItemPool.where(id: item_pool.id).update_all(id: item.id)
    item_pool = ItemPool.find(item.id)

    Categorization.create!(category:, categorized: item)
    categorization = Categorization.new(category:, categorized: item_pool)

    assert categorization.valid?, categorization.errors.full_messages.to_sentence
    categorization.save!
  end

  test "a record can't be in the same category twice" do
    category = create(:category)
    item_pool = create(:item_pool)
    Categorization.create!(category:, categorized: item_pool)

    refute Categorization.new(category:, categorized: item_pool).valid?
  end
end
