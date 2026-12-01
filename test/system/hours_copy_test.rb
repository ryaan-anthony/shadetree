require "application_system_test_case"

# CAT-06 (SH-060): "Copy to weekdays" puts Monday's times on Monday to Friday and leaves the
# weekend as it is (owner, 2026-12-01); Save keeps them.
class HoursCopyTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    visit new_user_session_path
    sign_in_with_form(users(:one).email)
    assert_text "Home"
  end

  test "an owner sets Monday, copies it to the weekdays, keeps Saturday's own hours and saves" do
    @business.update!(weekly_hours: { "6" => { "opens" => "09:00", "closes" => "12:00" } })
    visit admin_hours_path
    check "Monday: open"
    fill_in "Monday opening time", with: "07:30"
    fill_in "Monday closing time", with: "16:00"
    click_on "Copy to weekdays"
    assert_selector "[role=status]", text: "Copied to Monday to Friday"
    assert_checked_field "Friday: open"
    assert_field "Friday closing time", with: "16:00"
    assert_field "Saturday closing time", with: "12:00"
    assert_unchecked_field "Sunday: open"
    click_on "Save hours"
    assert_text "Hours saved."
    hours = @business.reload.weekly_hours
    assert_equal %w[1 2 3 4 5 6], hours.keys.sort
    assert_equal({ "opens" => "07:30", "closes" => "16:00" }, hours["5"])
    assert_equal({ "opens" => "09:00", "closes" => "12:00" }, hours["6"])
  end

  test "a new business, every day closed, copies 8 am to 5 pm to Monday to Friday" do
    visit admin_hours_path
    assert_unchecked_field "Monday: open"
    click_on "Copy to weekdays"
    assert_selector "[role=status]", text: "Copied to Monday to Friday"
    assert_checked_field "Monday: open"
    assert_checked_field "Friday: open"
    assert_unchecked_field "Saturday: open"
    assert_unchecked_field "Sunday: open"
    assert_field "Wednesday opening time", with: "08:00"
    assert_field "Wednesday closing time", with: "17:00"
  end
end
