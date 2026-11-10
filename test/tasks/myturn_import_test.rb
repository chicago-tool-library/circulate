require "test_helper"
require "rake"

class MyturnImportTest < ActiveSupport::TestCase
  setup do
    Circulate::Application.load_tasks if Rake::Task.tasks.empty?
    @user = create(:admin_user)
    @env = {
      "CSV_FILE" => file_fixture("myturn_items.csv").to_s,
      "LIBRARY_ID" => @user.library_id.to_s,
      "AUTHOR" => @user.email
    }
  end

  def run_import
    original = @env.keys.index_with { |key| ENV[key] }
    ENV.update(@env)
    task = Rake::Task["myturn:import"]
    task.reenable
    capture_io { task.invoke }
  ensure
    ENV.update(original)
  end

  test "collapses items with the same name into a single item pool" do
    run_import

    tent = ItemPool.find_by!(name: "Tent")
    assert_equal [101, 102], tent.reservable_items.order(:number).pluck(:number)
    assert_equal 2, tent.reload.reservable_items_count
    assert_equal "A 4-person tent", tent.description.to_plain_text
    assert_equal "camping", tent.other_names
  end

  test "imports item details" do
    run_import

    item = ReservableItem.find_by!(number: 101)
    assert_equal "4p", item.size
    assert_equal "REI", item.brand
    assert_equal "Half Dome", item.model
    assert_equal "SN1", item.serial
    assert_equal Money.from_amount(249.99), item.purchase_price
    assert_equal({
      "image_url" => "https://example.com/tent.jpg",
      "dimensions" => "20x30x40",
      "weight" => "10 lb",
      "item_type" => "Tent",
      "supplier" => "REI"
    }, item.myturn_metadata)

    assert_equal Money.from_amount(249.99), ReservableItem.find_by!(number: 102).purchase_price
  end

  test "maps MyTurn statuses" do
    run_import

    assert_equal "active", ReservableItem.find_by!(number: 101).status
    assert_equal "maintenance", ReservableItem.find_by!(number: 102).status
    assert_equal "missing", ReservableItem.find_by!(number: 104).status

    retired = ReservableItem.find_by!(number: 103)
    assert_equal "retired", retired.status
    assert_equal "unknown", retired.retired_reason
    assert_equal "Sleeping Bag", retired.item_pool.name
  end

  test "reports accurate counts and skips bad rows" do
    out, _err = run_import

    assert_includes out, "Imported 4 items successfully. 1 had non-numeric Item IDs and were skipped. 1 rows failed to import."
    assert_equal 4, ReservableItem.count
    assert_equal ["Lantern", "Sleeping Bag", "Tent"], ItemPool.order(:name).pluck(:name)
  end

  test "can be run again without duplicating records" do
    run_import
    run_import

    assert_equal 4, ReservableItem.count
    assert_equal 3, ItemPool.count
  end

  test "moves an existing item to the pool matching its MyTurn name" do
    old_pool = create(:item_pool, name: "Old Tent Name", creator: @user)
    existing = create(:reservable_item, item_pool: old_pool, number: 101, status: "pending", creator: @user)

    run_import

    existing.reload
    assert_equal "Tent", existing.item_pool.name
    assert_equal "pending", existing.status, "doesn't overwrite the status of existing items"
    assert_equal 0, old_pool.reload.reservable_items_count
  end
end
