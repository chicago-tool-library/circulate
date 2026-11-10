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

  task import: :environment do
    path = ENV["CSV_FILE"]
    library = Library.find(ENV["LIBRARY_ID"])
    user = User.find_by!(email: ENV["AUTHOR"])

    # Map MyTurn's "Status(es)" column onto a Circulate item status. Anything unrecognized
    # (including "Available" or "Checked Out") is treated as active.
    myturn_status_to_circulate = ->(myturn_status) do
      case myturn_status.downcase
      when /retired/ then "retired"
      when /missing|lost/ then "missing"
      when /maintenance|repair/ then "maintenance"
      else "active"
      end
    end

    successful_imports = 0
    failed_imports = 0
    failures = []
    non_numeric_ids = 0
    statuses_seen = Hash.new(0)

    CSV.foreach(path, headers: true) do |row|
      item_number = begin
        Integer(row["Item ID"])
      rescue ArgumentError, TypeError
        non_numeric_ids += 1
        next
      end

      myturn_status = row["Status(es)"].to_s.strip
      statuses_seen[myturn_status] += 1
      status = myturn_status_to_circulate.call(myturn_status)

      Audited.audit_class.as_user(user) do
        ActsAsTenant.with_tenant(library) do
          # Look items up by number alone so that re-importing moves an item to a new pool
          # when its name changed in MyTurn.
          item = ReservableItem.find_or_initialize_by(number: item_number)

          ActiveRecord::Base.transaction do
            item_pool = ItemPool.create_with(creator: user).find_or_create_by!(name: row["Name"].to_s.strip)
            item_pool.update!(
              description: row["Description"],
              other_names: row["Keywords"]
            )

            if item.new_record?
              item.creator = user
              item.status = status
              # MyTurn doesn't record why an item was retired, but Circulate requires a reason.
              item.retired_reason = "unknown" if status == "retired"
            end

            item.update!(
              item_pool:,
              size: row["Size"],
              brand: row["Manufacturer"],
              model: row["Model"],
              serial: row["Serial Number"],
              purchase_price: Monetize.parse(row["Replacement Cost"].presence),
              myturn_metadata: {
                image_url: row["Image"].presence&.chomp("|"),
                dimensions: row["Dimensions (WxHxD)"].presence,
                weight: row["Weight"].presence,
                item_type: row["Item Type"].presence,
                supplier: row["Source / Supplier"].presence
              }.compact
            )
          end

          successful_imports += 1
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

    puts "Imported #{successful_imports} items successfully. #{non_numeric_ids} had non-numeric Item IDs and were skipped. #{failed_imports} rows failed to import."
    puts "MyTurn statuses seen: #{statuses_seen.map { |s, count| "#{s.presence || "(blank)"} (#{count}) => #{myturn_status_to_circulate.call(s)}" }.join(", ")}"
    failures.each do |failure|
      puts failure
    end
  end
end
