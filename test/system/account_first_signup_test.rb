require "application_system_test_case"

class AccountFirstSignupTest < ApplicationSystemTestCase
  setup do
    ENV["FEATURE_ACCOUNT_FIRST_SIGNUP"] = "on"
    create(:document, name: "Borrow Policy")
    create(:agreement_document)
  end

  teardown do
    ENV["FEATURE_ACCOUNT_FIRST_SIGNUP"] = "off"
  end

  def sign_up
    visit signup_url

    fill_in "Email", with: "nora@example.com"
    fill_in "Password", with: "password", match: :prefer_exact
    fill_in "Repeat your password", with: "password", match: :prefer_exact
    click_on "Create Account"

    assert_text "Join the tool library"
    assert_text "Rent camping gear"
  end

  def fill_in_profile
    assert_selector "li.step-item.active", text: "Profile"
    fill_in "Full name", with: "N. K. Jemisin"
    fill_in "Phone number", with: "312-123-4567"
    fill_in "Address", with: "23 N. Street"
    fill_in "ZIP", with: "60647"
    click_on "Save and Continue"

    assert_selector "li.step-item.active", text: "About You"
    select "35 to 44", from: "How old are you?"
    click_on "Save and Continue"

    assert_selector "li.step-item.active", text: "Agreement"
    first("label", text: "I have read, understand, and agree to these terms.").click
    click_on "Continue"
  end

  test "makes an account, then joins the tool library with a break in the middle" do
    sign_up

    within("#program-tools") { click_on "Get Started" }
    click_on "Start", exact: true
    assert_selector "li.step-item.active", text: "Rules"
    click_on "Continue"
    assert_selector "li.step-item.active", text: "Profile"

    visit account_home_url
    within("#program-tools") { click_on "Pick Up Where You Left Off" }
    fill_in_profile

    assert_selector "li.step-item.active", text: "Payment"
    click_on "Pay in-person"

    assert_text "You've joined the tool library!"
    click_on "Go to My Account"
    assert_text "bring your proof of address and photo ID"
  end

  test "makes an account, then signs up to rent camping gear" do
    checkout = Object.new
    checkout.define_singleton_method(:prepare_to_collect_payment_info) { |user| Result.failure("no Stripe in this test") }

    StripeCheckout.stub(:build, checkout) do
      sign_up

      within("#program-camping") { click_on "Get Started" }
      click_on "Start", exact: true
      fill_in_profile

      assert_selector "li.step-item.active", text: "Card"
      click_on "Finish Without a Card"
    end

    assert_text "You're ready to rent camping gear!"
    click_on "Browse Camping Gear"
    assert_current_path item_pools_path
  end
end
