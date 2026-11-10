module ItemsHelper
  include Pagy::Frontend

  attr_reader :filter_params

  def item_categories(item)
    item.categories.select(:id, :name)
      .order(:name)
      .map { |obj| link_to(obj.name, items_path(category: obj.id)) }
      .join(", ")
  end

  def item_status_name(status)
    Item::STATUS_NAMES[status]
  end

  def item_status_options(disabled_statuses: [])
    Item.statuses.map do |key, value|
      description = " (#{Item::STATUS_DESCRIPTIONS[key]})" if Item::STATUS_DESCRIPTIONS[key]
      ["#{Item::STATUS_NAMES[key]}#{description}", key].tap do |option|
        option << {disabled: true} if disabled_statuses.include?(key)
      end
    end
  end

  # "Unknown" is only set by imports, so it can't be chosen in the admin UI.
  def item_retired_reason_options(disabled_statuses: [])
    Item.retired_reasons.except("unknown").map do |key, value|
      description = " (#{Item::RETIRED_REASON_DESCRIPTIONS[key]})" if Item::RETIRED_REASON_DESCRIPTIONS[key]
      ["#{Item::RETIRED_REASON_NAMES[key]}#{description}", key].tap do |option|
        option << {disabled: true} if disabled_statuses.include?(key)
      end
    end
  end

  def item_power_source_options
    Item.power_sources.map do |key, value|
      [value.titleize, key]
    end
  end

  def hold_duration_options
    [
      ["Default (#{Hold::DEFAULT_HOLD_DURATION} days)", nil],
      ["1 day (next open day only)", 1]
    ]
  end

  def item_powered_by_label(item)
    Item.power_sources[item.power_source]&.titleize
  end

  def borrow_policy_options
    BorrowPolicy.alpha_by_code.map do |borrow_policy|
      ["(#{borrow_policy.code}) #{borrow_policy.name}: #{borrow_policy.description}", borrow_policy.id]
    end
  end

  def category_nav(categories, current_category = nil)
    return unless categories

    tag.ul class: "nav tag-nav" do
      categories.map { |category|
        is_parent = category.parent_id.nil?
        tag.li(class: "nav-item #{"active" if category.id == current_category&.id} #{"parent" if is_parent}") {
          is_parent ? link_to(category.name, category: category.id) : "&nbsp;&nbsp;".html_safe * category.path_ids.size + "-".html_safe + link_to(category.name, category: category.id)
        }
      }.join.html_safe
    end
  end

  def status_hint(item)
    status_maintenance_hint = item.persisted? ? link_to("create a ticket", new_admin_item_ticket_path(item)) : "create a ticket"
    "Only active items can be checked out. To mark an item as in maintenance, please #{status_maintenance_hint}.".html_safe
  end

  class TreeNode
    attr_accessor :children
    attr_accessor :value

    def initialize(value)
      self.value = value
      self.children = {}
    end

    def [](key)
      children[key]
    end

    def []=(key, value)
      children[key] = value
    end
  end

  def category_tree_nav(categories, current_category = nil, count_method = :visible_items_count)
    root = TreeNode.new(nil)
    categories.sort_by { |c| c.path_ids.size }.each do |category|
      parent = category.path_ids[0..-2].reduce(root) { |node, id| node[id] }
      parent[category.id] = TreeNode.new(category)
    end

    tag.nav(class: "tree-nav", data: {controller: "tree-nav"}) do
      concat(tag.ul do
        root.children.values.sort_by { |node| node.value.name.downcase }.map do |node|
          concat(render_tree_node(node, current_category, count_method))
        end
      end)
    end
  end

  def render_tree_node(node, current_value, count_method)
    has_children = node.children.size > 0
    tag.li(class: "tree-node", data: {id: node.value.id}) do
      # NOTE: This does not reflect current query / category selection
      count = node.value.send(count_method)

      concat(link_to((node.value.name + "&nbsp;(#{count})").html_safe, add_filter_param(:category, node.value.id)))

      if has_children
        concat(
          tag.button(
            '<i class="icon icon-arrow-right">Toggle subcategories</i>'.html_safe,
            class: "tree-node-toggle",
            data: {action: "tree-nav#toggle"},
            "aria-expanded": false
          )
        )

        concat(tag.ul(class: "tree-node-children") do
          node.children.values.sort_by { |node| node.value.name }.map do |child|
            concat(render_tree_node(child, current_value, count_method))
          end
        end)
      end
    end
  end

  def rotated_variant(image, options = {})
    if image.metadata.key? "rotation"
      options[:rotate] ||= image.metadata["rotation"].to_i
    end
    image.variant(options) if image.variable?
  end

  def item_image_url(image, options = {})
    if ENV["IMAGEKIT_URL"].present?
      transforms = if options[:resize_to_limit]
        width, height = options[:resize_to_limit]
        ["tr=w-#{width}", "h-#{height}", "c-at_max"]
      else
        []
      end

      if image.metadata.key? "rotation"
        transforms << "rt-#{image.metadata["rotation"]}"
      end

      parts = [
        ENV["IMAGEKIT_URL"],
        image.blob.key
      ]
      unless transforms.empty?
        parts << "?"
        parts << transforms.join(",")
      end

      parts.join
    else
      # fallback when there isn't an image proxy in place
      url_for(rotated_variant(image, options))
    end
  end

  def full_item_number(item)
    item.complete_number
  end

  # Admins see both statuses side by side, so each is labeled with a tooltip
  def item_status_label(item)
    status_label item.full_status_name, css_class: "item-status", tooltip: "item status"
  end

  def borrow_status_label(item, tooltip: "borrow status")
    return unless item.active?

    status_label item.borrow_status_name,
      css_class: "borrow-status #{Item::BORROW_STATUS_CSS_CLASSES[item.borrow_status]}",
      tooltip: tooltip
  end

  # Members see a single label: how borrowable an active item is, or why an item
  # that has left circulation can't be borrowed at all.
  def member_item_status_label(item)
    if item.active?
      borrow_status_label(item, tooltip: nil)
    else
      status_label item.member_status_name, css_class: "item-status"
    end
  end

  def days_until_due_label(item)
    return unless show_days_until_due?(item)

    days = (item.due_on - Time.zone.today).to_i
    text = case days
    when 0 then "Due today"
    when 1 then "Due tomorrow"
    else "Due in #{pluralize(days, "day")}"
    end

    tag.span text, class: "label item-days-until-due"
  end

  private def status_label(name, css_class:, tooltip: nil)
    css_class = "tooltip tooltip-bottom #{css_class}" if tooltip

    tag.span name, class: "label #{css_class}", data: {tooltip: tooltip}
  end

  def audit_item_status(audit)
    status_change = audit.audited_changes["status"]
    case status_change
    when Array
      item_status_name(status_change[1])
    when String
      item_status_name(status_change)
    end
  end

  def loan_description(loan)
    link = link_to preferred_or_default_name(loan.member), [:admin, loan.member]
    "Currently on loan to ".html_safe + link + "."
  end

  def item_location_span(item)
    location = []
    location << "area #{item.location_area}" unless item.location_area.blank?
    location << "shelf #{item.location_shelf}" unless item.location_shelf.blank?

    location.join(", ")
  end

  def add_filter_param(param, value)
    (filter_params || {}).merge(param => value).sort.to_h
  end

  private

  def show_days_until_due?(item)
    item.checked_out_exclusive_loan.present? &&
      item.holdable? &&
      item.active_holds.empty? &&
      !item.overdue?
  end
end
