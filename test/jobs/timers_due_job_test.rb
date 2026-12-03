require "test_helper"

# JOB-11: a timer left running is reminded once the day's hours are over, and stops at 12 hours,
# marked "Check this time".
class TimersDueJobTest < ActiveJob::TestCase
  include PermissionHelpers

  setup do
    @business = businesses(:one)
    @owner = users(:one)
    @marcus = member_with_role(:technician)
    as_business(@business) do
      @business.update!(timezone: "America/New_York", weekly_hours: WeeklyHours::WEEKDAYS_8_TO_5)
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ], properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      job = Job.create!(client:, property: client.properties.first, title: "Pruning")
      job.line_items.create!(name: "Pruning", quantity: 4, unit: "hour", unit_price: "80")
      @visit = job.visits.new(scheduled_on: Date.new(2026, 12, 2), timing: "anytime", assignee_ids: [ @marcus.id ]).tap { _1.schedule!(by: @owner) }
    end
  end

  def at(clock) = ActiveSupport::TimeZone["America/New_York"].parse("2026-12-02 #{clock}") # a Wednesday

  test "reminded once after hours, then stopped at 12 hours" do
    travel_to(at("09:00")) { as_business(@business) { TimeTracking.start!(@visit, user: @marcus) } }
    travel_to(at("16:50")) { TimersDueJob.perform_now }
    assert_equal 0, as_business(@business) { Notification.where(kind: "timer_running").count }, "not yet: open till 5"
    travel_to(at("17:05")) { TimersDueJob.perform_now }
    travel_to(at("17:15")) { TimersDueJob.perform_now }
    assert_equal [ @marcus.id ], as_business(@business) { Notification.where(kind: "timer_running").pluck(:user_id) }, "once"
    travel_to(at("21:05")) { TimersDueJob.perform_now }
    entry = as_business(@business) { TimeEntry.sole }
    assert_equal [ at("21:00"), true ], [ entry.stopped_at, entry.check_time ]
    assert_equal 12, as_business(@business) { WorkEntry.sum(:quantity).to_i }
  end
end
