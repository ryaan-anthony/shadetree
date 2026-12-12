require "application_system_test_case"

# #646: the "Name your business" step picks the browser's time zone, never a reported UTC.
class BusinessTimeZoneTest < ApplicationSystemTestCase
  setup do
    User.create!(email: "zone-owner@example.com", password: "password123", first_name: "Earl", confirmed_at: Time.current)
    visit new_user_session_path
  end

  teardown { page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "") }

  def browser_zone(zone) = page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: zone)

  def name_the_business
    fill_in "Business name", with: "Earl's Handyman"
    select Industry.options.first.first, from: "What kind of work do you do?"
    click_on "Create business"
  end

  test "the browser's zone is picked and saved, even one the list doesn't name" do
    browser_zone("America/Detroit")
    sign_in_with_form "zone-owner@example.com"
    assert_selector "h1", text: "Name your business"
    assert_equal "America/Detroit", find_field("Time zone").value
    name_the_business
    assert_text "Earl's Handyman is ready."
    assert_equal "America/Detroit", Business.find_by!(name: "Earl's Handyman").timezone
  end

  test "a browser that says UTC picks nothing, and Home asks for the zone" do
    browser_zone("Etc/UTC")
    sign_in_with_form "zone-owner@example.com"
    assert_selector "h1", text: "Name your business"
    assert_equal "", find_field("Time zone").value
    name_the_business
    assert_text "Earl's Handyman is ready."
    visit admin_root_path
    within("#time-zone-unset") { click_on "Set your time zone" }
    assert_selector "#business_timezone"
  end
end
