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

  # Image downloads are stubbed: broken.jpg fails, and everything else gets the test image.
  def fetch_image(url)
    @fetched_urls << url
    raise Myturn::ImageDownloader::Error, "status 404 Not Found" if url.include?("broken")
    [file_fixture("tool-image.jpg").binread, "image/jpeg"]
  end

  def run_import
    @fetched_urls = []
    original = @env.keys.index_with { |key| ENV[key] }
    ENV.update(@env)
    task = Rake::Task["myturn:import"]
    task.reenable
    Myturn::ImageDownloader.stub(:fetch, ->(url) { fetch_image(url) }) do
      capture_io { task.invoke }
    end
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
      "myturn_id" => "101",
      "image_url" => "https://example.com/tent-a.jpg",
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

    disabled = ReservableItem.find_by!(number: 106)
    assert_equal "B-106", disabled.myturn_id, "strips the prefix from the number but keeps the MyTurn ID"
    assert_equal "retired", disabled.status
    assert_equal "unknown", disabled.retired_reason
  end

  test "reports accurate counts and skips bad rows" do
    out, _err = run_import

    assert_includes out, "Imported 7 items successfully. 1 had unrecognized Item IDs and were skipped. 1 rows failed to import."
    assert_equal 7, ReservableItem.count
    assert_equal ["Drill", "Lantern", "Sleeping Bag", "Tent"], ItemPool.order(:name).pluck(:name)
  end

  test "can be run again without duplicating records" do
    run_import
    run_import

    assert_equal 7, ReservableItem.count
    assert_equal 4, ItemPool.count
  end

  test "matches item pool names ignoring case" do
    run_import

    pool = ItemPool.find_by!(name: "Sleeping Bag")
    assert_equal [103, 107, 108], pool.reservable_items.order(:number).pluck(:number)
    assert_equal "Warm bag", pool.description.to_plain_text, "blank descriptions don't clear it"
  end

  test "renames an item pool to the title case spelling" do
    pool = create(:item_pool, name: "lantern", creator: @user)

    run_import

    assert_equal "Lantern", pool.reload.name
    assert_equal [104], pool.reservable_items.pluck(:number)
  end

  test "stores blank values and zero costs as nil" do
    run_import

    item = ReservableItem.find_by!(number: 107)
    assert_nil item.model
    assert_nil item.size
    assert_nil item.purchase_price
  end

  test "assigns categories from item types and names, falling back for unmatched pools" do
    tents = create(:category, name: "Tents")
    sleeping_bags = create(:category, name: "Sleeping Bags")
    camping = create(:category, name: "Camping & Outdoors")

    out, _err = run_import

    assert_equal [tents], ItemPool.find_by!(name: "Tent").categories.to_a
    assert_equal [sleeping_bags], ItemPool.find_by!(name: "Sleeping Bag").categories.to_a
    assert_equal [camping], ItemPool.find_by!(name: "Drill").categories.to_a
    assert_includes out, "item pools matched no categories and were put in Camping & Outdoors: Drill"
    assert_includes out, "Item types missing from config/myturn_categories.yml: Tent (1)"
  end

  test "creates missing categories under the top category" do
    out, _err = run_import

    camping = Category.find_by!(name: "Camping & Outdoors")
    assert_nil camping.parent
    lights = Category.find_by!(name: "Camp Lights & Flashlights")
    assert_equal camping, lights.parent
    assert_equal [lights], ItemPool.find_by!(name: "Lantern").categories.to_a
    assert_equal [camping], ItemPool.find_by!(name: "Drill").categories.to_a
    assert_includes out, "Camping & Outdoors > Camp Lights & Flashlights"

    assert_no_difference("Category.count") { run_import }
  end

  test "creates missing categories where the categories tree puts them" do
    config = Tempfile.new(["categories", ".yml"])
    config.write(<<~YAML)
      top_category: Camping & Outdoors
      categories:
        Sleeping:
          Sleeping Bags:
          Sleeping Pads:
            - Cots
        Lighting:
          - Lanterns
      item_types: {}
      name_patterns:
        - pattern: sleeping bag
          categories: [Sleeping Bags]
        - pattern: lantern
          categories: [Lanterns]
        - pattern: tent
          categories: [Tents]
    YAML
    config.close
    sleeping = create(:category, name: "Sleeping", parent: create(:category, name: "Elsewhere"))
    @env["CATEGORIES_FILE"] = config.path

    out, _err = run_import

    camping = Category.find_by!(name: "Camping & Outdoors")
    assert_equal sleeping, Category.find_by!(name: "Sleeping Bags").parent
    assert_equal "Elsewhere", sleeping.reload.parent.name, "doesn't move existing categories"
    assert_equal "Lighting", Category.find_by!(name: "Lanterns").parent.name
    assert_equal camping, Category.find_by!(name: "Lighting").parent
    assert_equal camping, Category.find_by!(name: "Tents").parent, "categories not in the tree go under the top category"
    refute Category.exists?(name: "Cots"), "only creates categories that are used"
    assert_includes out, "Sleeping (under Elsewhere, not Camping & Outdoors)"
  ensure
    config&.unlink
  end

  test "only adds categories, without duplicating or removing any" do
    tents = create(:category, name: "Tents")
    other = create(:category, name: "Party & Event Supplies")
    pool = create(:item_pool, name: "Tent", creator: @user, categories: [other])

    run_import
    run_import

    assert_equal [other, tents].sort_by(&:id), pool.reload.categories.sort_by(&:id)
  end

  test "attaches images to items, downloading each URL once" do
    out, _err = run_import

    assert_equal "tent-a.jpg", ReservableItem.find_by!(number: 101).image.filename.to_s
    assert_equal "tent-b.jpg", ReservableItem.find_by!(number: 102).image.filename.to_s
    assert_equal ReservableItem.find_by!(number: 107).image.blob, ReservableItem.find_by!(number: 108).image.blob
    refute ReservableItem.find_by!(number: 104).image.attached?
    assert_equal @fetched_urls.uniq, @fetched_urls, "downloads each URL once"
    assert_includes out, "Item ID 104: couldn't download https://example.com/broken.jpg (status 404 Not Found)"
  end

  test "gives each item pool the image most of its items share" do
    run_import

    sleeping_bag = ItemPool.find_by!(name: "Sleeping Bag")
    assert_equal "bag-b.jpg", sleeping_bag.image.filename.to_s
    assert_equal ReservableItem.find_by!(number: 107).image.blob, sleeping_bag.image.blob

    assert_equal "tent-a.jpg", ItemPool.find_by!(name: "Tent").image.filename.to_s, "uses the lowest-numbered item's image on a tie"
    refute ItemPool.find_by!(name: "Lantern").image.attached?
  end

  test "doesn't replace existing images" do
    pool = create(:item_pool, name: "Tent", creator: @user)
    pool.image.attach(io: file_fixture("tool-image.jpg").open, filename: "uploaded.jpg")

    run_import
    run_import

    assert_equal "uploaded.jpg", pool.reload.image.filename.to_s
    refute_includes @fetched_urls, "https://example.com/tent-a.jpg", "the second run doesn't download images again"
  end

  test "imports fees onto item pools" do
    out, _err = run_import

    sleeping_bag = ItemPool.find_by!(name: "Sleeping Bag")
    assert_equal Money.from_amount(1.50), sleeping_bag.periodic_fee, "uses the fee most items share"
    assert_equal 1, sleeping_bag.periodic_fee_period
    assert_equal Money.new(0), sleeping_bag.usage_fee

    lantern = ItemPool.find_by!(name: "Lantern")
    assert_equal Money.from_amount(3), lantern.usage_fee, "a per-loan fee is charged once"
    assert_equal Money.new(0), lantern.periodic_fee

    refute ItemPool.find_by!(name: "Drill").usage_fee?
    assert_includes out, "Unrecognized fees in MyTurn's Amount / Fee column (not imported): [WEEK:5] (1)"
  end

  test "uses the higher fee when a pool's items are tied" do
    out, _err = run_import

    tent = ItemPool.find_by!(name: "Tent")
    assert_equal Money.from_amount(2), tent.periodic_fee, "a daily fee beats a per-loan fee of the same amount"
    assert_equal Money.new(0), tent.usage_fee
    assert_includes out, "Item pools whose items were tied between different fees in MyTurn (used the higher fee): Tent"
  end

  test "doesn't change fees already set in Circulate" do
    lantern = create(:item_pool, name: "Lantern", creator: @user, usage_fee: 10)

    out, _err = run_import

    assert_equal Money.from_amount(10), lantern.reload.usage_fee
    assert_includes out, "Set fees on 2 item pools. 1 already had fees and were left alone."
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
