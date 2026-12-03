require "test_helper"

# #584: the booked visits a change to hours, closures or a time zone would touch.
class BookedVisitsTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @business.update!(timezone: "America/New_York", weekly_hours: WeeklyHours::WEEKDAYS_8_TO_5)
    @owner = users(:one)
    @monday = @business.today.next_occurring(:monday) + 7
    as_business(@business) do
      @client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      @job = Job.create!(client: @client, title: "Gutters")
    end
  end

  def visit(on = @monday, job: @job, **attrs)
    as_business(@business) do
      job.visits.new({ scheduled_on: on, timing: "exact", start_time: "09:00", duration_minutes: 60 }.merge(attrs)).schedule!(by: @owner, notify_client: false)
    end
  end

  def booked(place = @business) = BookedVisits.new(place)
  def closure(**attrs) = as_business(@business) { Closure.new(reason: "Holiday", starts_on: @monday, **attrs).tap(&:valid?) }

  test "a closure covers visits on its days, at its times; anytime visits count on a part day" do
    nine, afternoon, anytime, tuesday = visit, visit(start_time: "14:00"), visit(timing: "anytime"), visit(@monday + 1)
    as_business(@business) do
      assert_equal [ nine, afternoon, anytime ].map(&:id).sort, booked.closure(closure).map(&:id).sort
      assert_equal [ afternoon, anytime ].map(&:id).sort, booked.closure(closure(part_of_day: true, start_time: "12:00")).map(&:id).sort
      assert_equal [ tuesday.id ], booked.closure(closure(starts_on: @monday + 1)).map(&:id)
    end
  end

  test "a visit running past midnight into a closed day counts" do
    late = visit(start_time: "22:00", duration_minutes: 180)
    visit(start_time: "20:00")
    as_business(@business) { assert_equal [ late.id ], booked.closure(closure(starts_on: @monday + 1)).map(&:id) }
  end

  test "the time zone list is exactly what the change moves: open visits with a time, past ones too" do
    future, window = visit, visit(timing: "window", start_time: "08:00", window_end_time: "10:00")
    visit(timing: "anytime")
    started = visit.tap { |v| as_business(@business) { v.start!(by: @owner) } }
    past = visit.tap { |v| as_business(@business) { v.update_columns(scheduled_on: @business.today - 3, starts_at: v.starts_at - 10.days) } }
    visit.tap { |v| as_business(@business) { v.complete!(by: @owner) } }
    visit.tap { |v| as_business(@business) { v.cancel!(by: @owner) } }
    listed = as_business(@business) { booked(Business.find(@business.id)).clock.map(&:id).sort }
    assert_equal [ future, window, started, past ].map(&:id).sort, listed

    before = as_business(@business) { Visit.pluck(:id, :starts_at).to_h }
    @business.update!(timezone: "America/Chicago")
    moved = as_business(@business) { Visit.pluck(:id, :starts_at).select { |id, at| before[id] != at }.map(&:first).sort }
    assert_equal moved, listed
  end

  test "only booked visits from today on: not finished, cancelled, started or past ones" do
    kept = visit
    visit.tap { |v| as_business(@business) { v.cancel!(by: @owner) } }
    visit.tap { |v| as_business(@business) { v.start!(by: @owner) } }
    past = visit
    as_business(@business) { past.update_columns(scheduled_on: @business.today - 3) }
    as_business(@business) { assert_equal [ kept.id ], booked.closure(closure(starts_on: @business.today - 7, ends_on: @monday)).map(&:id) }
  end

  test "hours: the visits a change leaves on a closed day or outside the hours, not those already outside" do
    monday, early, saturday = visit, visit(@monday + 1, start_time: "07:00"), visit(@monday + 5)
    as_business(@business) do
      no_mondays = WeeklyHours.new(WeeklyHours::WEEKDAYS_8_TO_5.except("1"))
      assert_equal [ monday.id ], booked.hours(no_mondays).map(&:id), "Tuesday at 7 and Saturday were already outside the hours"
      later = WeeklyHours.new(WeeklyHours::WEEKDAYS_8_TO_5.merge("1" => { "opens" => "10:00", "closes" => "17:00" }))
      assert_equal [ monday.id ], booked.hours(later).map(&:id)
      assert_equal [ early, saturday ].map(&:id), booked.when_closed.map { _1.visit.id }
      assert_equal "You're closed on Saturdays.", booked.when_closed.last.reason
    end
  end

  test "a location's visits are its own; on the business's clock, branches on its zone count too" do
    @business.update!(plan_overrides: { "features" => { "locations" => true } })
    north, west = as_business(@business) { [ Location.create!(name: "North"), Location.create!(name: "West", timezone: "America/Denver") ] }
    main_visit = visit
    north_visit = visit(job: as_business(@business) { Job.create!(client: @client, title: "North job", location: north) })
    west_visit = visit(job: as_business(@business) { Job.create!(client: @client, title: "West job", location: west) })
    as_business(@business) do
      assert_equal [ main_visit.id ], booked.closure(closure).map(&:id)
      assert_equal [ main_visit, north_visit ].map(&:id).sort, booked.clock.map(&:id).sort
      assert_equal [ west_visit.id ], booked(west).clock.map(&:id)
    end
  end

  test "coming closures for clients: under way or within 3 weeks, yearly ones on this year's dates" do
    today = @business.today
    as_business(@business) do
      Closure.create!(reason: "Far", starts_on: today + 22)
      soon = Closure.create!(reason: "Soon", starts_on: today + 3, ends_on: today + 5)
      now = Closure.create!(reason: "Now", starts_on: today - 1, ends_on: today + 1)
      yearly = Closure.create!(reason: "Yearly", starts_on: Date.new(today.year - 2, today.month, today.day) + 10, repeats_yearly: true)
      found = OpeningHours.new(@business).coming_closures(today)
      assert_equal [ [ now, today - 1, today + 1 ], [ soon, today + 3, today + 5 ] ], found.first(2)
      assert_equal [ yearly, today + 10, today + 10 ], found.last
    end
  end
end
