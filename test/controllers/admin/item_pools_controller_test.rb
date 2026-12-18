require "test_helper"

module Admin
  class ItemPoolsControllerTest < ActionDispatch::IntegrationTest
    include Devise::Test::IntegrationHelpers

    setup do
      @item_pool = create(:item_pool, :with_image)
      sign_in create(:admin_user)
    end

    test "the availability calendar shows how many items are available, reserved, and in buffer days" do
      travel_to Time.zone.parse("2027-01-01 12:00") do
        item_pool = create(:item_pool, :unnumbered, unnumbered_count: 5, reservation_policy: create(:reservation_policy, buffer_days: 2))
        reservation = create(:reservation, status: "approved",
          pickup_event: create(:event, start: Time.zone.parse("2027-01-04 10:00")),
          dropoff_event: create(:event, start: Time.zone.parse("2027-01-06 10:00")))
        create(:reservation_hold, item_pool:, reservation:, quantity: 3)

        get admin_item_pool_availability_url(item_pool)

        assert_response :success
        assert_select "[data-test-date='2027-01-03'] [title='Available']", text: "5"
        assert_select "[data-test-date='2027-01-03'] .text-gray", count: 0
        assert_select "[data-test-date='2027-01-06'] [title='Available']", text: "2"
        assert_select "[data-test-date='2027-01-06'] [title='Out on reservations']", text: "3 reserved"
        assert_select "[data-test-date='2027-01-06'] .text-gray", count: 1
        assert_select "[data-test-date='2027-01-07'] [title='Available']", text: "2"
        assert_select "[data-test-date='2027-01-07'] .text-gray", text: "3 in buffer"
        assert_select "[data-test-date='2027-01-07'] .text-gray", count: 1
        assert_select "[data-test-date='2027-01-09'] [title='Available']", text: "5"
        assert_select "[data-test-date='2027-01-09'] .text-gray", count: 0
      end
    end

    test "the availability calendar moves to any month, past or future" do
      travel_to Time.zone.parse("2027-01-15 12:00") do
        item_pool = create(:item_pool, :unnumbered, unnumbered_count: 5)
        reservation = create(:reservation, status: "approved",
          pickup_event: create(:event, start: Time.zone.parse("2026-06-08 10:00")),
          dropoff_event: create(:event, start: Time.zone.parse("2026-06-10 10:00")))
        create(:reservation_hold, item_pool:, reservation:, quantity: 2)

        get admin_item_pool_availability_url(item_pool)
        assert_select ".navbar-primary", text: "January 2027"
        assert_select "a[aria-label='Previous month'][href*='month=2026-12']"
        assert_select "a[aria-label='Next month'][href*='month=2027-02']"

        get admin_item_pool_availability_url(item_pool, month: "2026-06")
        assert_select ".navbar-primary", text: "June 2026"
        assert_select "[data-test-date='2026-06-09'] [title='Available']", text: "3"
        assert_select "[data-test-date='2026-06-09'] [title='Out on reservations']", text: "2 reserved"

        get admin_item_pool_availability_url(item_pool, month: "2035-03")
        assert_select ".navbar-primary", text: "March 2035"

        get admin_item_pool_availability_url(item_pool, month: "nonsense")
        assert_select ".navbar-primary", text: "January 2027"
      end
    end

    test "uploading a new image replaces the old one even when delete is checked" do
      old_blob = @item_pool.image.blob

      patch admin_item_pool_url(@item_pool), params: {item_pool: {image: fixture_file_upload("tool-image.jpg", "image/jpeg"), delete_image: "1"}}

      assert @item_pool.reload.image.attached?
      refute_equal old_blob, @item_pool.image.blob
    end

    test "checking delete without uploading removes the image" do
      patch admin_item_pool_url(@item_pool), params: {item_pool: {delete_image: "1"}}

      refute @item_pool.reload.image.attached?
    end
  end
end
