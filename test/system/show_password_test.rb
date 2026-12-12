require "application_system_test_case"

# #647: "Show password" on sign-in and on the reset page shows what was typed.
class ShowPasswordTest < ApplicationSystemTestCase
  test "sign-in: the box shows the password, and signing in still works" do
    visit new_user_session_path
    fill_in "Email", with: users(:one).email
    fill_in "Password", with: "password123"
    assert_selector "#user_password[type=password]"
    check "Show password"
    assert_selector "#user_password[type=text]"
    uncheck "Show password"
    assert_selector "#user_password[type=password]"
    check "Show password"
    sign_in_with_form users(:one).email
    assert_current_path admin_root_path
  end

  test "reset: one box shows both new-password fields, and saving lands in the app" do
    visit edit_user_password_path(reset_password_token: users(:one).send_reset_password_instructions)
    fill_in "New password", with: "brand new phrase"
    fill_in "Confirm new password", with: "brand new phrase"
    check "Show password"
    assert_selector "#user_password[type=text]"
    assert_selector "#user_password_confirmation[type=text]"
    click_on "Save password and sign in"
    assert_current_path admin_root_path
  end
end
