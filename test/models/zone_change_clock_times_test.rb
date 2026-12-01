require "test_helper"

# Owner, 2026-12-01: when a business or location changes time zone, booked visits and request
# follow-ups keep their clock times on their own date (JOB-02, CAT-07).
class ZoneChangeClockTimesTest < ActiveSupport::TestCase
  include PermissionHelpers # member_with_role

  setup do
    @business = businesses(:one)
    @business.update!(timezone: "Pacific/Honolulu")
    @owner = users(:one)
    @tech = member_with_role(:technician)
    as_business(@business) do
      @client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      @job = Job.create!(client: @client, title: "Evening lights")
    end
  end

  DEC5 = Date.new(2026, 12, 5)

  def visit(job = @job, **attrs)
    as_business(@business) do
      job.visits.new({ scheduled_on: DEC5, timing: "exact", start_time: "22:00", duration_minutes: 60 }.merge(attrs)).schedule!(by: @owner)
    end
  end

  def times(record) = as_business(@business) { record.reload.then { [ _1.scheduled_on, _1.start_time, _1.window_end_time ] } }

  test "a business's new zone keeps visits' clock times on their date; finished visits and anytime ones don't move" do
    late, window, anytime = visit, visit(timing: "window", start_time: "20:00", window_end_time: "22:00"), visit(timing: "anytime")
    done = visit(start_time: "21:00")
    as_business(@business) { done.complete!(by: @owner) }
    assert_equal Time.utc(2026, 12, 6, 8), late.starts_at

    @business.update!(timezone: "America/New_York")
    assert_equal [ DEC5, "22:00", nil ], times(late)
    assert_equal Time.utc(2026, 12, 6, 3), late.starts_at, "10 pm in New York"
    assert_equal [ DEC5, "20:00", "22:00" ], times(window)
    assert_equal [ DEC5, nil, nil ], times(anytime)
    assert_equal Time.utc(2026, 12, 6, 7), done.reload.starts_at, "it happened at that moment"
    assert as_business(@business) { late.client_up_to_date? }, "the client knows the same clock time, so isn't emailed and is still reminded"
    assert_equal %w[scheduled], as_business(@business) { late.events.map(&:kind) }
  end

  test "after the switch, a crew-only change keeps the time and a real change reads the new zone" do
    late = visit
    @business.update!(timezone: "America/New_York")
    as_business(@business) do
      late = Visit.find(late.id)
      late.reschedule!({ assignee_ids: [ @tech.id ] }, by: @owner)
      assert_equal Time.utc(2026, 12, 6, 3), late.reload.starts_at
      assert_equal %w[scheduled reassigned], late.events.map(&:kind)
      late.reschedule!({ scheduled_on: Date.new(2026, 12, 8), start_time: "21:00" }, by: @owner)
      assert_equal Time.utc(2026, 12, 9, 2), late.reload.starts_at, "9 pm in New York"
    end
  end

  test "a save that doesn't change the time keeps what's stored" do
    late = visit
    as_business(@business) do
      late.update_columns(starts_at: Time.utc(2026, 12, 6, 12)) # 2 am the next day there: not on its own date
      late = Visit.find(late.id)
      late.reschedule!(late.move_attributes(on: DEC5, to: @tech.id), by: @owner)
      assert_equal Time.utc(2026, 12, 6, 12), late.reload.starts_at
      assert late.times_unchanged?
    end
  end

  test "locations on the business's zone follow it; one with its own zone doesn't; its own change moves its own" do
    @business.update!(plan_overrides: { "features" => { "locations" => true } })
    follows, own = as_business(@business) do
      [ Location.create!(name: "Kona yard"), Location.create!(name: "Denver yard", timezone: "America/Denver") ]
    end
    jobs = as_business(@business) { [ follows, own ].map { Job.create!(client: @client, title: "At #{_1.name}", location: _1) } }
    at_follows, at_own = jobs.map { visit(_1) }
    request = as_business(@business) { ServiceRequest.create!(client: @client, source: "phone", description: "Lights", location: follows) }
    follow_up = as_business(@business) { RequestFollowUp.assign!(request, { user: @owner, scheduled_on: DEC5, timing: "exact", start_time: "22:00" }, by: @owner) }
    denver_start = at_own.starts_at

    @business.update!(timezone: "America/New_York")
    assert_equal [ DEC5, "22:00", nil ], times(at_follows)
    assert_equal Time.utc(2026, 12, 6, 3), at_follows.starts_at
    assert_equal Time.utc(2026, 12, 6, 3), follow_up.reload.starts_at, "request follow-ups too"
    assert_equal denver_start, at_own.reload.starts_at

    as_business(@business) { own.update!(timezone: "America/Chicago") }
    assert_equal [ DEC5, "22:00", nil ], times(at_own)
    assert_equal Time.utc(2026, 12, 6, 4), at_own.starts_at, "10 pm in Chicago"
  end
end
