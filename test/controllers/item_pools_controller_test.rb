require "test_helper"

class ItemPoolsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test "should get index" do
    create(:item_pool)
    get item_pools_url
    assert_response :success
  end

  test "shows item pool images on the index" do
    item_pool = create(:item_pool, :with_image)
    get item_pools_url
    assert_select "#item-pool-#{item_pool.id} .item-image img[alt='#{item_pool.name}']"
  end

  test "should show item pool when not signed in" do
    item_pool = create(:item_pool)
    get item_pool_url(item_pool)
    assert_response :success
  end

  test "shows the item pool's image" do
    item_pool = create(:item_pool, :with_image)
    get item_pool_url(item_pool)
    assert_select "img[alt='#{item_pool.name}']"
  end

  test "shows sign in link when not signed in" do
    item_pool = create(:item_pool)
    get item_pool_url(item_pool)
    assert_select "a[href='#{new_user_session_path}']", text: "Sign in"
  end

  test "should show item pool when signed in" do
    member = create(:member, :with_user)
    sign_in(member.user)
    item_pool = create(:item_pool)
    get item_pool_url(item_pool)
    assert_response :success
  end

  test "shows the item pool to a staff user without a member record" do
    sign_in create(:admin_user)
    item_pool = create(:item_pool)

    get item_pool_url(item_pool)

    assert_response :success
    assert_select ".reserve-item-form", text: /choose one of your existing reservations/, count: 0
    assert_select ".reserve-item-form a[href='#{new_account_reservation_path(item_pool_id: item_pool.id)}']", text: "Create a New Reservation"
  end

  test "only offers to create a reservation when a member has no upcoming reservations" do
    member = create(:verified_member_with_membership)
    sign_in member.user
    item_pool = create(:item_pool)

    get item_pool_url(item_pool)

    assert_select ".reserve-item-form", text: /choose one of your existing reservations/, count: 0
    assert_select ".reserve-item-form a", text: "Create a New Reservation"
  end

  test "does not show sign in link when signed in" do
    member = create(:member, :with_user)
    sign_in(member.user)
    item_pool = create(:item_pool)
    get item_pool_url(item_pool)
    assert_select "a[href='#{new_user_session_path}']", count: 0
  end

  def calendar_day(date)
    "#availability [data-date='#{date}']"
  end

  # Requests run in the library's time zone, so reservations are set up in it too
  def on_december_9(&block)
    Time.use_zone("America/Chicago") do
      travel_to(Time.zone.parse("2026-12-09 12:00"), &block)
    end
  end

  test "shows how many items are available each day" do
    on_december_9 do
      item_pool = create(:item_pool)
      create_list(:reservable_item, 2, item_pool:)
      create(:reservation_hold, item_pool:, reservation: create(:reservation, :approved), quantity: 2)

      get item_pool_url(item_pool)

      assert_select "#availability .navbar-primary", text: "December 2026"
      assert_select "#{calendar_day("2026-12-10")} .calendar-event.text-error[title='None available']", text: "0"
      assert_select "#{calendar_day("2026-12-20")} .calendar-event.text-success[title='2 available']", text: "2"
      assert_select "#{calendar_day("2026-12-08")} .calendar-event", count: 0, message: "past days aren't shown"
    end
  end

  test "highlights the current reservation on the calendar" do
    on_december_9 do
      member = create(:verified_member_with_membership)
      sign_in member.user
      reservation = create(:reservation, member:, name: "Camping trip")
      post account_current_reservation_url, params: {reservation_id: reservation.id}

      get item_pool_url(create(:item_pool))

      assert_select "#availability p", text: /The dates for Camping trip are highlighted/
      assert_select "#{calendar_day("2026-12-09")}.calendar-range.range-start"
      assert_select "#{calendar_day("2026-12-12")}.calendar-range"
      assert_select "#{calendar_day("2026-12-16")}.calendar-range.range-end"
      assert_select "#{calendar_day("2026-12-17")}.calendar-range", count: 0
    end
  end

  test "moves between months, from this month to a year ahead" do
    on_december_9 do
      item_pool = create(:item_pool)

      get item_pool_url(item_pool, month: "2027-03")
      assert_select "#availability .navbar-primary", text: "March 2027"
      assert_select "a[aria-label='Previous month'][href*='month=2027-02']"
      assert_select "a[aria-label='Next month'][href*='month=2027-04']"

      get item_pool_url(item_pool, month: "2026-06")
      assert_select "#availability .navbar-primary", text: "December 2026", message: "past months show this month"
      assert_select "button[aria-label='Previous month'][disabled]"

      get item_pool_url(item_pool, month: "2030-01")
      assert_select "#availability .navbar-primary", text: "November 2027", message: "stops a year ahead"
      assert_select "button[aria-label='Next month'][disabled]"

      get item_pool_url(item_pool, month: "nonsense")
      assert_select "#availability .navbar-primary", text: "December 2026"
    end
  end

  test "doesn't show fees for a pool without them" do
    get item_pool_url(create(:item_pool))

    assert_select "h2", text: "Fees", count: 0
  end

  test "shows an item pool's fees" do
    item_pool = create(:item_pool, usage_fee: 5, periodic_fee: 10, periodic_fee_period: 7)

    get item_pool_url(item_pool)

    assert_select ".item-pool-fees", text: /\$5\.00 to borrow, plus \$10\.00 per week\.\s+A partial week is charged as a full week\./
  end

  test "shows what a pool's fees would be for the current reservation" do
    member = create(:verified_member_with_membership)
    sign_in member.user
    reservation = create(:reservation, member:)
    item_pool = create(:item_pool, usage_fee: 5)
    post account_current_reservation_url, params: {reservation_id: reservation.id}

    get item_pool_url(item_pool)

    assert_select ".item-pool-fees", text: /each one would cost \$5\.00/
  end

  test "shows what the items already reserved will cost" do
    member = create(:verified_member_with_membership)
    sign_in member.user
    reservation = create(:reservation, member:)
    item_pool = create(:item_pool, usage_fee: 5)
    create_list(:reservable_item, 2, item_pool:)
    create(:reservation_hold, reservation:, item_pool:, quantity: 2)
    post account_current_reservation_url, params: {reservation_id: reservation.id}

    get item_pool_url(item_pool)

    assert_select ".item-pool-fees", text: /The 2 items you've reserved for #{reservation.name}.*will cost \$10\.00/m
  end

  test "doesn't offer submitted reservations for adding items" do
    member = create(:verified_member_with_membership)
    sign_in member.user
    create(:reservation, member:, name: "Still planning")
    create(:reservation, member:, name: "Already sent", status: "requested")

    get item_pool_url(create(:item_pool, :unnumbered, unnumbered_count: 5))

    assert_select "li", text: /Still planning/ do
      assert_select "button", text: "Select"
    end
    assert_select "li", text: /Already sent/ do
      assert_select "button", count: 0
      assert_select ".text-muted", text: "Already submitted"
    end
  end

  def sign_in_with_current_reservation
    member = create(:verified_member_with_membership)
    sign_in member.user
    reservation = create(:reservation, member:, name: "Camping trip")
    post account_current_reservation_url, params: {reservation_id: reservation.id}
    reservation
  end

  def item_pool_with_items(name, count: 1)
    create(:item_pool, name:).tap { |item_pool| create_list(:reservable_item, count, item_pool:) }
  end

  def book_up(item_pool)
    create(:reservation_hold, reservation: create(:reservation, :approved), item_pool:, quantity: item_pool.reservable_items.count)
  end

  test "filters to item pools available for the current reservation by default" do
    sign_in_with_current_reservation
    available = item_pool_with_items("Tent")
    booked = item_pool_with_items("Stove")
    book_up(booked)

    get item_pools_url

    assert_select "#item-pool-#{available.id}"
    assert_select "#item-pool-#{booked.id}", count: 0
    assert_select "input[name=available][checked]"
  end

  test "shows every item pool when the filter is turned off" do
    sign_in_with_current_reservation
    available = item_pool_with_items("Tent")
    booked = item_pool_with_items("Stove")
    book_up(booked)

    get item_pools_url(available: 0)

    assert_select "#item-pool-#{available.id}"
    assert_select "#item-pool-#{booked.id}"
    assert_select "label.form-switch", text: /Only show items available for Camping trip/
    assert_select "input[name=available][checked]", count: 0
  end

  test "only offers the filter while building a reservation" do
    sign_in create(:verified_member_with_membership).user
    booked = item_pool_with_items("Stove")
    book_up(booked)

    get item_pools_url

    assert_select "#item-pool-#{booked.id}"
    assert_select "input[name=available]", count: 0
  end

  test "combines the filter with a category, keeping it when changing categories" do
    sign_in_with_current_reservation
    camping = create(:category, name: "Camping")
    cooking = create(:category, name: "Cooking")
    available = item_pool_with_items("Tent").tap { |pool| pool.categories << camping }
    booked = item_pool_with_items("Lantern").tap { |pool| pool.categories << camping }
    book_up(booked)
    item_pool_with_items("Stove").tap { |pool| pool.categories << cooking }

    get item_pools_url(category: camping.id)

    assert_select "#item-pool-#{available.id}"
    assert_select "#item-pool-#{booked.id}", count: 0
    assert_select "input[type=hidden][name=category][value='#{camping.id}']"
    assert_select ".tree-nav a[href='#{item_pools_path(category: cooking.id)}']"
    assert_select ".chip a.btn-clear[href='#{item_pools_path}']"
  end

  test "keeps the filter off when changing categories" do
    sign_in_with_current_reservation
    camping = create(:category, name: "Camping")
    cooking = create(:category, name: "Cooking")
    available = item_pool_with_items("Tent").tap { |pool| pool.categories << camping }
    booked = item_pool_with_items("Lantern").tap { |pool| pool.categories << camping }
    book_up(booked)
    item_pool_with_items("Stove").tap { |pool| pool.categories << cooking }

    get item_pools_url(available: 0, category: camping.id)

    assert_select "#item-pool-#{available.id}"
    assert_select "#item-pool-#{booked.id}"
    assert_select "input[name=available][checked]", count: 0
    assert_select ".tree-nav a[href*='available=0'][href*='category=#{cooking.id}']"
    assert_select ".chip a.btn-clear[href='#{item_pools_path(available: 0)}']"
  end

  test "explains when nothing is available" do
    sign_in_with_current_reservation
    book_up(item_pool_with_items("Stove"))

    get item_pools_url

    assert_select ".empty-title", text: "Nothing is available for Camping trip"
  end

  test "only shows members active items" do
    item_pool = create(:item_pool)
    active = create(:reservable_item, item_pool:)
    inactive = %w[pending maintenance missing retired].map do |status|
      create(:reservable_item, item_pool:, status:, retired_reason: ("broken" if status == "retired"))
    end

    get item_pool_url(item_pool)

    assert_select "td", text: active.number.to_s
    inactive.each do |item|
      assert_select "td", text: item.number.to_s, count: 0
      assert_select "td", text: ReservableItem::STATUS_NAMES[item.status], count: 0
    end
  end

  test "only counts active items on the item pools list" do
    category = create(:category, name: "Camping")
    item_pool = create(:item_pool, name: "Tent", categories: [category])
    create(:reservable_item, item_pool:)
    %w[pending maintenance missing retired].each do |status|
      create(:reservable_item, item_pool:, status:, retired_reason: ("broken" if status == "retired"))
    end
    CategoryNode.refresh

    get item_pools_url

    assert_select "#item-pool-#{item_pool.id} .item-info", text: /Tent\s+\(1\)/
    assert_select ".tree-nav a", text: /Camping\W+\(1\)/
  end
end
