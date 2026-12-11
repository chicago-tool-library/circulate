require "application_system_test_case"

class ReservationMailerTest < ApplicationSystemTestCase
  include ReservationsHelper

  setup do
    ActionMailer::Base.deliveries.clear
  end

  test "#reservation_requested lists the items, times, and fees" do
    tent_pool = create(:item_pool, :unnumbered, name: "Tent", unnumbered_count: 5, usage_fee: 10)
    stove_pool = create(:item_pool, :unnumbered, name: "Stove", unnumbered_count: 5)
    reservation = create(:reservation, name: "Camping trip")
    create(:reservation_hold, reservation:, item_pool: tent_pool, quantity: 2)
    create(:reservation_hold, reservation:, item_pool: stove_pool, quantity: 1)
    reservation.update!(status: "requested")

    ReservationMailer.with(reservation:).reservation_requested.deliver_now

    expected_subject = "Your reservation for #{reservation.started_at.to_fs(:short_date)}: Waiting for staff approval"
    # Shown in the library's time zone, even though the mailer runs outside of a request
    pickup, dropoff = Time.use_zone("America/Chicago") {
      [reservation_event_datetime(reservation.pickup_event), reservation_event_datetime(reservation.dropoff_event)]
    }

    assert_delivered_email(to: reservation.member.email) do |html, text, _, subject|
      assert_equal expected_subject, subject

      [html, text].each do |part|
        assert_includes part, expected_subject
        assert_includes part, "Camping trip"
        assert_includes part, pickup
        assert_includes part, dropoff
        assert_includes part, account_reservation_path(reservation)
      end

      assert_includes text, "- Stove x 1: Free"
      assert_includes text, "- Tent x 2: $20.00"
      assert_includes text, "Total: 3 items, $20.00"

      assert_match %r{Tent</td>\s*<td[^>]*>2</td>\s*<td[^>]*>\$20.00</td>}, html
      assert_match %r{Stove</td>\s*<td[^>]*>1</td>\s*<td[^>]*>Free</td>}, html
      assert_match %r{Total</td>\s*<td[^>]*>3</td>\s*<td[^>]*>\$20.00</td>}, html
    end
  end

  test "#review_requested includes HTML and text parts when a reservation is submitted" do
    reservation = create(:reservation)
    admin_user = create(:user, role: "admin", library: reservation.library)

    ReservationMailer.with(reservation:).review_requested.deliver_now

    expected_subject = "Reservation ready for review"

    assert_delivered_email(to: admin_user.email) do |html, text, _, subject|
      assert_equal expected_subject, subject
      assert_includes html, expected_subject, "mail should include subject in html part"
      assert_includes text, expected_subject, "mail should include subject in text part"
    end
  end

  test "#reviewed includes html and text parts containing the notes when approved" do
    reservation = create(:reservation, :approved)

    ReservationMailer.with(reservation:).reviewed.deliver_now

    message = "Your reservation for #{reservation.started_at.to_fs(:short_date)}: Approved"

    assert_delivered_email(to: reservation.member.email) do |html, text, _, subject|
      assert_equal message, subject

      assert_includes html, message, "mail should include approval message in html part"
      assert_includes html, reservation.notes, "mail should include approval notes in html part"

      assert_includes text, message, "mail should include approval message in text part"
      assert_includes text, reservation.notes, "mail should include approval notes in text part"
    end
  end

  test "#reviewed includes html and text parts containing the notes when rejected" do
    reservation = create(:reservation, :rejected)

    ReservationMailer.with(reservation:).reviewed.deliver_now

    message = "Your reservation for #{reservation.started_at.to_fs(:short_date)}: Not approved"

    assert_delivered_email(to: reservation.member.email) do |html, text, _, subject|
      assert_equal message, subject

      assert_includes html, message, "mail should include rejection message in html part"
      assert_includes html, reservation.notes, "mail should include rejection notes in html part"

      assert_includes text, message, "mail should include rejection message in text part"
      assert_includes text, reservation.notes, "mail should include rejection notes in text part"
    end
  end
end
