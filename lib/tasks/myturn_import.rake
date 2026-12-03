# For reference, these are the columns in a complete export (shown in alphabetical order):
#
# "Additional Image"
# "Admin Notes"
# "Agreement that must be signed to checkout the item"
# "Amount / Fee"
# "Attachment"
# "Author"
# "Between Buffer Days"
# "Categories"
# "Color"
# "Condition"
# "Current Location"
# "Daily Late Fee"
# "Date Created"
# "Date Last Edited"
# "Date Last Updated"
# "Date Purchased"
# "Default Loan Length"
# "Default Scheduled Maintenance Plan"
# "Description"
# "Dimensions (WxHxD)"
# "Eco Rating"
# "Embodied Carbon"
# "Emission Factor"
# "Excluded Fulfillment Methods"
# "Featured"
# "Floating"
# "Goes Home"
# "Grace period on late fees (in days)"
# "Historical Cost"
# "Home Location"
# "Image"
# "Item ID"
# "Item Type"
# "Keywords"
# "Location Code"
# "Maintenance Plan After Each Check In"
# "Manufacturer"
# "Max Frequency Units"
# "Max Frequency"
# "Max Output"
# "Maximum number of renewals"
# "Maximum number that may be reserved"
# "Maximum percentage of inventory that may be reserved"
# "Maximum Reservation Length"
# "Min Frequency Units"
# "Min Frequency"
# "Model"
# "Name"
# "Now Buffer Days"
# "Post-Description Text"
# "Pre-Description Text"
# "Product Code / UPC"
# "Publisher"
# "Purchased"
# "Replacement Cost"
# "Serial Number"
# "Size"
# "Source / Supplier"
# "Status(es)"
# "Tax(es)"
# "Weight"

namespace :myturn do
  task reset: :environment do
    raise unless Rails.env.development?
    ReservationLoan.delete_all
    ReservationHold.delete_all
    ReservableItem.delete_all
    ItemPool.delete_all
  end

  # Imports from CSV_FILE if it's set, otherwise downloads the inventory export from MyTurn.
  task import: :environment do
    rows = if ENV["CSV_FILE"].present?
      CSV.foreach(ENV["CSV_FILE"], headers: true)
    else
      raise "Set CSV_FILE or MYTURN_USERNAME and MYTURN_PASSWORD" unless Myturn.configured?
      CSV.parse(Myturn::Client.new.inventory_csv, headers: true)
    end
    library = Library.find(ENV["LIBRARY_ID"])
    user = User.find_by!(email: ENV["AUTHOR"])

    # Map MyTurn's "Status(es)" column onto a Circulate item status. Anything unrecognized
    # (including "Available" or "Checked Out") is treated as active.
    myturn_status_to_circulate = ->(myturn_status) do
      case myturn_status.downcase
      when /retired|disabled/ then "retired"
      when /missing|lost/ then "missing"
      when /maintenance|repair/ then "maintenance"
      else "active"
      end
    end

    # Find the pool for a MyTurn item name, ignoring case so that "Sleeping bag" and
    # "Sleeping Bag" share a pool. When spellings differ, the one already in title case wins.
    # Names aren't titleized directly because that mangles names like "20L Pack" or "Pop-up Tent".
    find_or_create_item_pool = ->(name) do
      pools = ItemPool.where("LOWER(name) = ?", name.downcase).to_a
      pool = pools.find { |p| p.name == p.name.titleize } || pools.first
      if pool.nil?
        ItemPool.create!(name:, creator: user)
      elsif pool.name != name && name == name.titleize && pool.name != pool.name.titleize
        pool.tap { |p| p.update!(name:) }
      else
        pool
      end
    end

    # Categories come from config/myturn_categories.yml (or CATEGORIES_FILE); see the comments there.
    category_config = YAML.load_file(ENV["CATEGORIES_FILE"].presence || Rails.root.join("config/myturn_categories.yml"))
    name_patterns = category_config.fetch("name_patterns").map { |rule|
      [Regexp.new(rule.fetch("pattern"), Regexp::IGNORECASE), rule.fetch("categories")]
    }
    unmapped_item_types = Hash.new(0)
    created_categories = []
    categorized_pool_ids = Set.new
    categories_by_name = {}
    misplaced_categories = []
    top_category_name = category_config.fetch("top_category")

    # Flatten the optional `categories` tree into {name => parent name}. Each level can be a
    # list of names or a hash of name => children (nil for none).
    category_parents = {}
    collect_parents = ->(tree, parent_name) do
      entries = tree.is_a?(Hash) ? tree : Array(tree).index_with(nil)
      entries.each do |name, children|
        raise "#{name} appears more than once in config/myturn_categories.yml categories" if category_parents.key?(name)
        category_parents[name] = parent_name
        collect_parents.call(children, name) if children
      end
    end
    collect_parents.call(category_config["categories"], top_category_name)

    # Find a category by name, creating it (and its parents) where the categories tree puts it,
    # or under the top category if the tree doesn't mention it. Existing categories aren't moved.
    find_or_create_category = ->(name) do
      categories_by_name[name] ||= begin
        parent_name = category_parents.fetch(name, top_category_name) unless name == top_category_name
        if (category = Category.find_by(name:))
          if category_parents.key?(name) && category.parent&.name != parent_name
            misplaced_categories << "#{name} (under #{category.parent&.name || "nothing"}, not #{parent_name})"
          end
          category
        else
          parent = find_or_create_category.call(parent_name) if parent_name
          Category.create!(name:, parent:).tap { |created| created_categories << created }
        end
      end
    end

    category_names_for = ->(pool_name, item_type) do
      names = name_patterns.select { |pattern, _| pattern.match?(pool_name) }.flat_map(&:last)
      if item_type && category_config.fetch("item_types").key?(item_type)
        names += category_config.fetch("item_types").fetch(item_type)
      elsif item_type
        unmapped_item_types[item_type] += 1
      end
      names.uniq
    end

    add_categories = ->(item_pool, categories) do
      (categories - item_pool.categories).each { |category| item_pool.categories << category }
    end

    # MyTurn's "Amount / Fee" column holds the fee for borrowing an item, like "[DAY:1.50]" (charged per
    # day) or "[LOAN:5]" (charged once per loan). Returns the matching item pool fee attributes, or
    # :unrecognized for anything else.
    parse_fee = ->(text) do
      match = text.to_s.match(/\A\[(DAY|LOAN):(\d+(?:\.\d+)?)\]\z/)
      return :unrecognized unless match

      amount = Money.from_amount(BigDecimal(match[2]))
      if match[1] == "DAY"
        {usage_fee: Money.new(0), periodic_fee: amount}
      else
        {usage_fee: amount, periodic_fee: Money.new(0)}
      end
    end
    fees_by_pool_id = Hash.new { |hash, key| hash[key] = [] }
    unrecognized_fees = Hash.new(0)

    successful_imports = 0
    imported_item_ids = []
    failed_imports = 0
    failures = []
    non_numeric_ids = 0
    statuses_seen = Hash.new(0)

    rows.each do |row|
      # MyTurn IDs may have a letter prefix, like "B-3026"; the number after it becomes the
      # item's number.
      myturn_id = row["Item ID"].to_s.strip
      match = myturn_id.match(/\A(?:[A-Za-z]+-)?(\d+)\z/)
      unless match
        non_numeric_ids += 1
        next
      end
      item_number = match[1].to_i

      myturn_status = row["Status(es)"].to_s.strip
      statuses_seen[myturn_status] += 1
      status = myturn_status_to_circulate.call(myturn_status)

      # Blank and whitespace-only values are stored as nil
      value = ->(column) { row[column].to_s.strip.presence }

      Audited.audit_class.as_user(user) do
        ActsAsTenant.with_tenant(library) do
          # Look items up by number alone so that re-importing moves an item to a new pool
          # when its name changed in MyTurn.
          item = ReservableItem.find_or_initialize_by(number: item_number)

          # Categories are created outside the row's transaction so that a failed row can't
          # roll back a category that later rows will use
          categories = category_names_for.call(row["Name"].to_s.strip, value.call("Item Type")).map(&find_or_create_category)

          row_pool = nil
          ActiveRecord::Base.transaction do
            item_pool = row_pool = find_or_create_item_pool.call(row["Name"].to_s.strip)
            # Every row for a pool repeats these, so a blank one shouldn't clear what's there
            item_pool.update!({
              description: value.call("Description"),
              other_names: value.call("Keywords")
            }.compact)
            add_categories.call(item_pool, categories)
            categorized_pool_ids << item_pool.id

            if item.new_record?
              item.creator = user
              item.status = status
              # MyTurn doesn't record why an item was retired, but Circulate requires a reason.
              item.retired_reason = "unknown" if status == "retired"
            end

            item.update!(
              item_pool:,
              size: value.call("Size"),
              brand: value.call("Manufacturer"),
              model: value.call("Model"),
              serial: value.call("Serial Number"),
              # MyTurn exports "0.00" when no cost was entered
              purchase_price: value.call("Replacement Cost")&.then { |cost| Monetize.parse(cost) }&.then { |price| price if price.positive? },
              myturn_metadata: {
                myturn_id:,
                image_url: value.call("Image")&.chomp("|"),
                dimensions: value.call("Dimensions (WxHxD)"),
                weight: value.call("Weight"),
                item_type: value.call("Item Type"),
                supplier: value.call("Source / Supplier")
              }.compact
            )
          end

          successful_imports += 1
          imported_item_ids << item.id
          if (fee_text = value.call("Amount / Fee"))
            fee = parse_fee.call(fee_text)
            if fee == :unrecognized
              unrecognized_fees[fee_text] += 1
            else
              fees_by_pool_id[row_pool.id] << fee
            end
          end
          if successful_imports % 100 == 0
            print(".")
            $stdout.flush
          end
        rescue ActiveRecord::RecordInvalid => e
          puts "Couldn't import Item ID #{row["Item ID"]}: #{e.message}"
          failures << "Item ID #{row["Item ID"]}: #{e.message}"
          failed_imports += 1
        end
      end
    end

    fallback_pools = Audited.audit_class.as_user(user) do
      ActsAsTenant.with_tenant(library) do
        ItemPool.where(id: categorized_pool_ids.to_a).where.missing(:categorizations).to_a.each do |item_pool|
          add_categories.call(item_pool, [find_or_create_category.call(category_config.fetch("top_category"))])
        end
      end
    end

    # MyTurn sets fees per item, but Circulate sets them per pool. A pool gets the fee most of its items
    # share, or the higher fee when they're tied (a daily fee beats a per-loan fee of the same amount).
    # Pools that already have a fee are left alone, so fees changed in Circulate survive a re-import.
    pools_given_fees = []
    pools_keeping_fees = []
    pools_with_tied_fees = []
    Audited.audit_class.as_user(user) do
      ActsAsTenant.with_tenant(library) do
        ItemPool.where(id: fees_by_pool_id.keys).find_each do |item_pool|
          votes = fees_by_pool_id[item_pool.id].tally
          fee, count = votes.max_by { |candidate, votes_for| [votes_for, candidate[:usage_fee] + candidate[:periodic_fee], candidate[:periodic_fee].positive? ? 1 : 0] }
          pools_with_tied_fees << item_pool.name if votes.count { |_, votes_for| votes_for == count } > 1

          if item_pool.usage_fee?
            pools_keeping_fees << item_pool.name
          elsif fee[:usage_fee].positive? || fee[:periodic_fee].positive?
            item_pool.update!(**fee, periodic_fee_period: 1)
            pools_given_fees << item_pool.name
          end
        end
      end
    end

    # Images are downloaded last, so slow or failed downloads don't hold up the rest of the import.
    # Items and pools that already have an image are left alone, so re-imports don't replace
    # photos uploaded in Circulate.
    downloader = Myturn::ImageDownloader.new
    attached_images = 0
    failed_image_urls = {}
    attach_image = ->(record, url, label) do
      # Don't retry a URL that already failed for another record
      return if failed_image_urls.key?(url)

      record.image.attach(downloader.blob_for(url))
      attached_images += 1
      if attached_images % 25 == 0
        print(".")
        $stdout.flush
      end
    rescue Myturn::ImageDownloader::Error => e
      failed_image_urls[url] = "#{label}: couldn't download #{url} (#{e.message})"
    end

    Audited.audit_class.as_user(user) do
      ActsAsTenant.with_tenant(library) do
        ReservableItem.where(id: imported_item_ids).where.missing(:image_attachment).find_each do |item|
          attach_image.call(item, item.image_url, "Item ID #{item.myturn_id}") if item.image_url.present?
        end

        # A pool uses the image most of its items share, or the lowest-numbered item's on a tie
        ItemPool.where(id: categorized_pool_ids.to_a).where.missing(:image_attachment).includes(:reservable_items).find_each do |item_pool|
          urls = item_pool.reservable_items.sort_by(&:number).filter_map(&:image_url)
          next if urls.empty?
          url = urls.tally.max_by { |candidate, count| [count, -urls.index(candidate)] }.first
          attach_image.call(item_pool, url, "Item pool #{item_pool.name}")
        end
      end
    end

    puts
    puts "Imported #{successful_imports} items successfully. #{non_numeric_ids} had unrecognized Item IDs and were skipped. #{failed_imports} rows failed to import."
    puts "MyTurn statuses seen: #{statuses_seen.map { |s, count| "#{s.presence || "(blank)"} (#{count}) => #{myturn_status_to_circulate.call(s)}" }.join(", ")}"
    puts "#{fallback_pools.size} item pools matched no categories and were put in #{category_config.fetch("top_category")}: #{fallback_pools.map(&:name).sort.join(", ")}" if fallback_pools.any?
    puts "Item types missing from config/myturn_categories.yml: #{unmapped_item_types.map { |type, count| "#{type} (#{count})" }.join(", ")}" if unmapped_item_types.any?
    puts "Created categories: #{created_categories.map { |category| [category.parent&.name, category.name].compact.join(" > ") }.sort.join(", ")}" if created_categories.any?
    puts "Set fees on #{pools_given_fees.size} item pools. #{pools_keeping_fees.size} already had fees and were left alone." if pools_given_fees.any? || pools_keeping_fees.any?
    puts "Item pools whose items were tied between different fees in MyTurn (used the higher fee): #{pools_with_tied_fees.sort.join(", ")}" if pools_with_tied_fees.any?
    puts "Unrecognized fees in MyTurn's Amount / Fee column (not imported): #{unrecognized_fees.map { |fee, count| "#{fee} (#{count})" }.join(", ")}" if unrecognized_fees.any?
    puts "Attached #{attached_images} images from #{downloader.download_count} downloads. #{failed_image_urls.size} image downloads failed." if attached_images > 0 || failed_image_urls.any?
    failed_image_urls.each_value { |failure| puts failure }
    puts "Categories that already exist somewhere other than config/myturn_categories.yml says, and weren't moved: #{misplaced_categories.join(", ")}" if misplaced_categories.any?
    failures.each do |failure|
      puts failure
    end
  end
end
