require "application_system_test_case"

# ACC-01 (#485): sign-up's "Did you mean …?" for a mistyped mail domain, and a short password
# saying how many characters it still needs.
class SignUpTest < ApplicationSystemTestCase
  test "a mistyped mail domain gets a suggestion that can be taken or turned down" do
    visit new_user_registration_path
    fill_in "First name", with: "Ana"
    fill_in "Work email", with: "ana@gmial.com"
    fill_in "Password", with: "short"
    assert_text "5 more to go"

    assert_selector "#email-suggestion", text: "Did you mean ana@gmail.com?"
    click_on "Use it"
    assert_field "Work email", with: "ana@gmail.com"
    assert_no_selector "#email-suggestion"

    fill_in "Work email", with: "ana@yahooo.com"
    fill_in "Password", with: "long enough phrase"
    check "I agree to the terms and privacy policy"
    click_on "Create account"
    assert_selector "#email-suggestion", text: "Did you mean ana@yahoo.com?"
    assert_current_path new_user_registration_path # shown before the account is made
    click_on "keep mine"
    assert_no_selector "#email-suggestion"
    assert_field "Work email", with: "ana@yahooo.com"

    fill_in "Work email", with: "ana@gmail.com"
    find_field("Password").click
    assert_no_selector "#email-suggestion" # a common domain spelt right gets nothing

    fill_in "Work email", with: "ana@yahooo.com"
    click_on "Create account"
    assert_current_path user_registration_path # kept as typed: the form goes
  end

  test "pressing Create account again with the suggestion showing keeps the address as typed" do
    visit new_user_registration_path
    fill_in "First name", with: "Ana"
    fill_in "Work email", with: "ana@hotmial.com"
    fill_in "Password", with: "long enough phrase"
    check "I agree to the terms and privacy policy"
    click_on "Create account"
    assert_selector "#email-suggestion", text: "Did you mean ana@hotmail.com?"
    click_on "Create account"
    assert_current_path user_registration_path
  end
end
