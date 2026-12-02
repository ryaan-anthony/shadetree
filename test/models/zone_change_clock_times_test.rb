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

  def visit(job = @job, notify_client: true, **attrs)
    as_business(@business) do
      job.visits.new({ scheduled_on: DEC5, timing: "exact", start_time: "22:00", duration_minutes: 60 }.merge(attrs)).schedule!(by: @owner, notify_client:)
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

  test "a window a spring-forward would close keeps its length, so the visit can still be started" do
    @business.update!(timezone: "Asia/Tokyo")
    early = visit(scheduled_on: Date.new(2027, 3, 14), timing: "window", start_time: "02:00", window_end_time: "03:00")
    repeated = visit(scheduled_on: Date.new(2026, 11, 1), start_time: "01:30")
    @business.update!(timezone: "America/New_York") # 2 am doesn't happen in New York that night
    assert_equal Time.utc(2026, 11, 1, 5, 30), repeated.reload.starts_at, "a repeated hour is the first, as Business#local_time reads it"
    assert_equal [ Time.utc(2027, 3, 14, 7), Time.utc(2027, 3, 14, 8) ], [ early.reload.starts_at, early.window_ends_at ], "3–4 am EDT"
    as_business(@business) { early.start!(by: @owner) }
    assert_equal "in_progress", early.reload.status
  end

  # ClockTimes hands zone names to Postgres: one it didn't know would fail a settings save.
  test "Postgres knows every time zone the settings offer" do
    known = ActiveRecord::Base.connection.select_values("SELECT name FROM pg_timezone_names").to_set
    assert_empty ActiveSupport::TimeZone.all.map { _1.tzinfo.identifier }.uniq.reject { known.include?(_1) }
  end

  test "a clock time a 30-minute fall-back repeats is the first, as Business#local_time reads it" do
    @business.update!(timezone: "Asia/Tokyo")
    repeated = visit(scheduled_on: Date.new(2027, 4, 4), start_time: "01:45") # Lord Howe Island: 2 am back to 1:30 am
    @business.update!(timezone: "Australia/Lord_Howe")
    assert_equal Time.utc(2027, 4, 3, 14, 45), repeated.reload.starts_at, "01:45 at +11, not at +10:30"
    assert_equal @business.local_time(Date.new(2027, 4, 4), "01:45"), repeated.starts_at
  end

  test "a change waiting to be sent to the client stays one, and undoing it leaves the client up to date" do
    as_business(@business) { @client.contact_methods.create!(kind: "email", value: "maria@example.com") }
    late = visit(notify_client: false) # the client knows 10 pm
    as_business(@business) { late.reschedule!({ start_time: "23:00" }, by: @owner) }
    assert as_business(@business) { late.reload.job.client_notice_due_at }, "the email about 11 pm is waiting"

    @business.update!(timezone: "America/New_York")
    as_business(@business) do
      late = Visit.find(late.id)
      assert_equal "changed", late.client_change_kind
      late.reschedule!({ start_time: "22:00" }, by: @owner)
      assert late.client_up_to_date?, "back to the 10 pm they were told"
    end
  end

  test "the zone change bumps the lock and takes a bounded number of queries, however many visits" do
    visits = Array.new(50) { visit }
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:sql].match?(/\A\s*(BEGIN|COMMIT|SAVEPOINT|RELEASE)/) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { @business.update!(timezone: "America/New_York") }
    assert_operator count, :<=, 8
    assert visits.map(&:reload).all? { _1.starts_at == Time.utc(2026, 12, 6, 3) && _1.lock_version == 1 }
  end

  test "a job moved to another location's zone keeps its open visits' clock times; finished ones keep their moment" do
    @business.update!(plan_overrides: { "features" => { "locations" => true } })
    denver = as_business(@business) { Location.create!(name: "Denver yard", timezone: "America/Denver") }
    late, done = visit, visit(start_time: "21:00")
    as_business(@business) { done.complete!(by: @owner) }
    as_business(@business) { @job.reload.update!(location: denver) }
    assert_equal Time.utc(2026, 12, 6, 5), late.reload.starts_at, "10 pm in Denver"
    assert_equal Time.utc(2026, 12, 6, 7), done.reload.starts_at
    assert as_business(@business) { late.client_up_to_date? }, "so the day-before reminder still goes"
  end
end
