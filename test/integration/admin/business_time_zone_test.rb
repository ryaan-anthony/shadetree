require "test_helper"

# #646: a business's time zone is a visible choice at setup, and a business left with none (or
# UTC) is asked to set it wherever its times are shown.
class Admin::BusinessTimeZoneTest < ActionDispatch::IntegrationTest
  setup do
    @owner = users(:one)
    @business = businesses(:one)
  end

  def new_owner
    User.create!(email: "zone-owner@example.com", password: "password123", first_name: "Earl", confirmed_at: Time.current)
  end

  def create_business(timezone)
    post admin_business_path, params: { business: { name: "Earl's Handyman", industry: Industry.options.first.last, timezone: }.compact }
    Business.find_by!(name: "Earl's Handyman")
  end

  test "Name your business shows a time zone picker, US zones first, with nothing picked without JavaScript" do
    sign_in new_owner
    get new_admin_business_path
    assert_select "select#business_timezone[data-controller='browser-timezone']" do
      assert_select "optgroup:first-of-type[label='United States'] option[value='America/Chicago']"
      assert_select "option[selected]", count: 0
    end
    assert_select "label[for='business_timezone']", /Time zone/
  end

  test "a zone chosen at setup is kept; one left blank (no JavaScript) leaves the business unset" do
    sign_in new_owner
    assert_equal "America/Chicago", create_business("America/Chicago").timezone

    other = User.create!(email: "zone-owner-2@example.com", password: "password123", first_name: "Rae", confirmed_at: Time.current)
    sign_in other
    post admin_business_path, params: { business: { name: "Rapid Rooter", industry: Industry.options.first.last, timezone: "" } }
    business = Business.find_by!(name: "Rapid Rooter")
    assert_nil business.timezone
    assert business.time_zone_unset?
  end

  test "a refused setup keeps the chosen zone selected" do
    sign_in new_owner
    post admin_business_path, params: { business: { name: "Earl's Handyman", industry: "", timezone: "America/Denver" } }
    assert_response :unprocessable_content
    assert_select "select#business_timezone option[selected][value='America/Denver']"
  end

  test "a business set up from a UTC browser sees the Home banner, which links to Settings" do
    sign_in new_owner
    business = create_business("Etc/UTC")
    assert business.time_zone_unset?

    get admin_root_path
    assert_select "#time-zone-unset", /Your times show in UTC/ do
      assert_select "a[href=?]", edit_admin_business_path(anchor: "business_timezone"), "Set your time zone"
    end
    assert_select "#todays-visits .card-subtitle", /times in UTC/ do
      assert_select "a", "Set your time zone"
    end
  end

  test "an existing business with no zone sees the banner until it sets one" do
    @business.update_columns(timezone: nil)
    sign_in @owner
    get admin_root_path
    assert_select "#time-zone-unset"

    patch admin_business_path, params: { business: { timezone: "America/New_York" } }
    get admin_root_path
    assert_select "#time-zone-unset", count: 0
    assert_select "#todays-visits .card-subtitle a", count: 0
  end

  test "a business with a real zone sees no banner" do
    sign_in @owner
    get admin_root_path
    assert_select "#time-zone-unset", count: 0
  end

  test "a technician isn't shown the banner, and My day says the owner can set the zone" do
    @business.update_columns(timezone: "")
    user = member_with_role(:technician, business: @business)
    sign_in user
    post switch_admin_business_path, params: { business: @business.uid }

    get admin_root_path
    assert_select "#time-zone-unset", count: 0
    get admin_my_day_path
    assert_select ".page-lede", /Times in UTC\. The owner can set your time zone in Settings\./
    assert_select ".page-lede a[href*='business/edit']", count: 0
  end

  test "the schedule and hours pages link to Settings while the zone is UTC" do
    @business.update_columns(timezone: "UTC")
    sign_in @owner
    get admin_schedule_path
    assert_select ".page-lede a", "Set your time zone"
    get admin_hours_path
    assert_select "a", "Set your time zone"
  end
end
