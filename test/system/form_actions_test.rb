require "application_system_test_case"

# PLT-27 (owner, 2026-12-19): a long form's actions stay in reach, and a field's problem shows as
# the kit's error under it: a bad format on leaving the field, an empty required one on submit.
class FormActionsTest < ApplicationSystemTestCase
  setup do
    visit new_user_session_path
    sign_in_with_form(users(:one).email)
    assert_text "Home"
  end

  test "a long form's actions ride at the bottom of the screen until the end of the form reaches them" do
    page.current_window.resize_to(360, 640)
    visit new_admin_client_path
    bar = find(".form-actions.is-stuck")
    assert_operator evaluate_script("arguments[0].getBoundingClientRect().bottom", bar), :<=, evaluate_script("window.innerHeight")
    assert_equal [ "Cancel", "Add client" ], bar.all("a, button, input[type=submit]").map { _1.text.presence || _1.value }

    execute_script("window.scrollTo(0, document.documentElement.scrollHeight)")
    assert_no_selector ".form-actions.is-stuck"
    assert_selector ".form-actions", text: "Add client"
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  test "a short form keeps its actions where they are" do
    visit new_admin_tax_rate_path
    assert_button "Add rate"
    assert_no_selector ".form-actions.is-stuck"
  end

  test "a bad email shows the kit's error on leaving the field, and goes once it's right" do
    visit new_admin_client_path
    email = find_field("Email", match: :first)
    email.fill_in(with: "bob@")
    find_field("Phone", match: :first).click
    assert_selector ".field .error-text", text: "Email isn't an email address"
    assert_equal "true", email["aria-invalid"]
    assert_includes email["aria-describedby"], "#{email[:id]}_error"

    email.fill_in(with: "bob@example.com")
    assert_no_selector ".error-text", text: "isn't an email address"
    assert_nil email["aria-invalid"]
  end

  test "an empty required field says so only on submit, under the field, with the focus on it" do
    visit new_admin_tax_rate_path
    name = find_field("Name")
    find_field("Rate").click # leaving Name empty says nothing yet
    assert_no_selector ".error-text"

    click_on "Add rate"
    assert_selector ".field .error-text", text: "Name can't be blank"
    assert_current_path new_admin_tax_rate_path
    assert_equal name[:id], evaluate_script("document.activeElement.id")
    assert_selector "#field-errors-status", text: "One thing to fix before saving.", visible: :all

    name.fill_in(with: "State sales tax")
    assert_no_selector ".error-text", text: "Name can't be blank"
  end
end
