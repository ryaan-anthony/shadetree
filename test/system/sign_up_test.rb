require "application_system_test_case"

# ACC-01 (#485): sign-up's "Did you mean …?" for a mistyped mail domain, and a short password
# saying how many characters it still needs.
class SignUpTest < ApplicationSystemTestCase
  # The form was sent. Where it lands depends on the clock, not on the suggestion: sent within the
  # anti-bot wait (AbuseProtection) it comes back filled in at /users; slower (a busy CI runner),
  # the account is made and setup opens. Asserting either one made these tests flaky.
  def assert_form_sent
    assert_no_current_path new_user_registration_path
    assert_includes [ user_registration_path, new_admin_business_path ], page.current_path
  end

  def fill_in_the_rest
    fill_in "First name", with: "Ana"
    fill_in "Password", with: "long enough phrase"
    check "I agree to the Terms of Service and Privacy Policy on behalf of my business."
  end

  test "a mistyped mail domain gets a suggestion that can be taken or turned down" do
    visit new_user_registration_path
    fill_in "Password", with: "short"
    assert_text "5 more to go"
    fill_in "Password", with: "long enough phrase"
    assert_selector "[data-password-strength-target=status]", text: "Password is long enough.", visible: :all

    fill_in "Work email", with: "ana@gmial.com"
    find_field("First name").click
    assert_selector "#email-suggestion", text: "Did you mean ana@gmail.com?"
    assert_selector "#user_email[aria-describedby~='email-suggestion']"
    assert_selector "#announcer", text: "Did you mean ana@gmail.com?", visible: :all
    click_on "Use ana@gmail.com"
    assert_field "Work email", with: "ana@gmail.com"
    assert_no_selector "#email-suggestion"

    fill_in_the_rest
    fill_in "Work email", with: "ana@yahooo.com"
    click_on "Create account" # the suggestion appears as it's pressed: shown, not sent
    assert_selector "#email-suggestion", text: "Did you mean ana@yahoo.com?"
    assert_current_path new_user_registration_path
    click_on "Keep ana@yahooo.com"
    assert_no_selector "#email-suggestion"
    assert_field "Work email", with: "ana@yahooo.com"
    click_on "Create account"
    assert_form_sent # kept as typed: the form goes
  end

  test "pressing Create account with the suggestion already showing keeps the address as typed" do
    visit new_user_registration_path
    fill_in "Work email", with: "ana@hotmial.com"
    fill_in_the_rest
    assert_selector "#email-suggestion", text: "Did you mean ana@hotmail.com?"
    click_on "Create account"
    assert_form_sent
  end

  test "Enter in the email field shows a new suggestion first, then sends what was typed" do
    visit new_user_registration_path
    fill_in_the_rest
    find_field("Work email").set("ana@outlok.com").send_keys(:enter)
    assert_selector "#email-suggestion", text: "Did you mean ana@outlook.com?"
    assert_current_path new_user_registration_path
    find_field("Work email").send_keys(:enter)
    assert_form_sent
  end

  test "real short domains are left alone; short providers only for a typo in the ending" do
    visit new_user_registration_path
    { "ana@box.net" => nil, "ana@gmc.com" => nil, "ana@sol.com" => nil, "ana@mx.com" => nil, "ana@max.com" => nil,
      "ana@gmail.com" => nil, "ana@aol.cm" => "ana@aol.com", "ana@yaho.com" => "ana@yahoo.com", "ana@outlok.com" => "ana@outlook.com" }.each do |typed, suggestion|
      fill_in "Work email", with: typed
      find_field("First name").click
      if suggestion
        assert_selector "#email-suggestion", text: "Did you mean #{suggestion}?"
      else
        assert_no_selector "#email-suggestion", wait: 0.5
      end
    end
  end
end
