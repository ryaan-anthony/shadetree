require "application_system_test_case"

# JOB-11: at 360 px a technician starts the visit with their timer, stops it, and types time they
# forgot, with nothing wider than the screen.
class TimeTrackingTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    @tech = User.create!(email: "tech-time@example.com", password: "password123", first_name: "Marcus", last_name: "Reyes", confirmed_at: Time.current)
    BusinessUser.create!(user: @tech, business: @business, role: "technician", welcome_dismissed_at: Time.current)
    Tenancy.with_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ],
                              properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      job = Job.create!(client:, property: client.properties.first, title: "Pruning")
      job.line_items.create!(name: "Pruning", quantity: 4, unit: "hour", unit_price: "80")
      @visit = job.visits.new(scheduled_on: @business.today, timing: "anytime", assignee_ids: [ @tech.id ]).tap { _1.schedule!(by: @owner) }
    end
  end

  def fits_the_screen = assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 360

  test "timer and typed time at 360 px" do
    page.current_window.resize_to(360, 800)
    visit new_user_session_path
    sign_in_with_form(@tech.email, "password123")
    assert_text "My day"
    visit admin_my_visit_path(@visit)
    assert_checked_field "Start my timer too"
    click_on "Start visit"
    assert_selector "#visit-time", text: "Stop timer"
    fits_the_screen
    click_on "Stop timer"
    assert_text "Timer stopped"
    click_on "Add time"
    stop = Time.current.in_time_zone(@visit.time_zone) - 5.minutes # typed time can't end in the future
    start = stop - 221.minutes
    skip "the visit's day hasn't had 3h 41m yet" unless start.to_date == stop.to_date
    find_field("Started").execute_script("this.value = '#{start.strftime("%H:%M")}'") # a time field's typing depends on the locale
    find_field("Stopped").execute_script("this.value = '#{stop.strftime("%H:%M")}'")
    fits_the_screen
    find("#time-entry-form [type=submit]").click
    assert_selector "#visit-time-totals", text: "3h 41m → 3.75 h"
    fits_the_screen
  ensure
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
  end
end
