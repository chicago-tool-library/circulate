require "application_system_test_case"
require "test_helpers/payments_helper"

class MemberPaymentTest < ApplicationSystemTestCase
  include PaymentsHelper

  def setup
    sign_in_as_admin
    @member = create(:verified_member_with_membership)
    create(:fine_adjustment, member: @member, amount_cents: -1350)
  end

  test "accepts a cash payment" do
    stub_square_sales
    visit admin_member_url(@member)
    click_on "Take Payment"

    within "#manual-payment" do
      fill_in "Payment amount", with: "15"
      select "cash", from: "Payment source"
      click_on "Save Payment"
    end

    assert_text "Payment recorded."
    click_on "Membership"

    assert_text "$-13.50"
    assert_text "$-1.50"
    assert_text "$15.00"
    assert_text "Cash payment"
  end

  test "matches a Square sale to a member" do
    sale = square_payment(id: "sale_1", amount: 1350)
    stub_square_sales(square_payment(id: "shirt", amount: 2500, card_details: nil, source_type: "CASH"), sale)
    stub_square_sale(sale)

    visit admin_member_url(@member)
    click_on "Take Payment"
    within("#square-sale-sale_1") { click_on "Record this sale" }

    assert_text "Recorded the $13.50 Square sale."
    assert_text "Square payment"
  end

  test "charges a saved card" do
    create(:payment_method, :active, user: @member.user, display_brand: "visa", last_four: "4242")
    stub_square_sales
    stub_stripe_charge(amount: 1350)

    visit admin_member_url(@member)
    click_on "Take Payment"
    accept_confirm { click_on "Charge Card" }

    assert_text "Charged $13.50 to Visa 4242."
    assert_text "Stripe payment"
  end

  test "forgives a member's fines" do
    skip "Disabled record payment button"

    @member = create(:verified_member_with_membership)
    create(:fine_adjustment, member: @member, amount_cents: -1000)

    visit admin_member_url(@member)

    click_on "Record Payment"

    assert_content "Create a Payment"

    fill_in "Payment amount", with: "8"
    select "forgiveness", from: "Payment source"

    click_on "Save Payment"

    assert_content "Balance: $-2.00"

    click_on "Account History"

    assert_content "$-10.00 Fine"
    assert_content "$8.00 Forgiven"
  end
end
