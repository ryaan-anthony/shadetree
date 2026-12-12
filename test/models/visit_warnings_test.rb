require "test_helper"

# JOB-02: warnings before booking (hours, closures, double-booking), several days at once, and
# telling the people going.
class VisitWarningsTest < ActiveSupport::TestCase
  include PermissionHelpers # member_with_role
  include ActionMailer::TestHelper

  setup do
    travel_to Time.utc(2026, 11, 23, 15) # the visits below are still to come (#502 warns about past ones)
    @business = businesses(:one)
    @business.update!(timezone: "America/New_York", weekly_hours: WeeklyHours::WEEKDAYS_8_TO_5)
    @owner = users(:one)
    @tech = member_with_role(:technician)
    as_business(@business) do
      maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      @job = Job.create!(client: maria, title: "Spring cleanup")
      other_client = Client.create!(display_name: "Sam Ortiz", contact_methods_attributes: [ { kind: "phone", value: "5550100101" } ])
      @other_job = Job.create!(client: other_client, title: "Gutter cleaning")
    end
  end

  def build(job = @job, **attrs)
    as_business(@business) do
      job.visits.new({ scheduled_on: Date.new(2026, 11, 24), timing: "exact", start_time: "09:00", duration_minutes: 120, assignee_ids: [ @tech.id ] }.merge(attrs)).tap(&:validate)
    end
  end

  def warnings(*visits) = as_business(@business) { VisitWarnings.for(visits) }

  test "a visit inside the hours, on an open day, with nobody double-booked, has no warnings" do
    assert_empty warnings(build)
  end

  test "outside the hours, on a closed day, and on a closure" do
    assert_equal [ "That's outside your hours (8 am–5 pm)." ], warnings(build(start_time: "16:00"))
    assert_equal [ "That's outside your hours (8 am–5 pm)." ], warnings(build(timing: "window", start_time: "13:00", window_end_time: "15:00", duration_minutes: 300)),
                 "even arriving at the window's start, the work runs past closing"
    assert_equal [ "That's outside your hours (8 am–5 pm)." ], warnings(build(timing: "window", start_time: "16:00", window_end_time: "18:00", duration_minutes: 30)),
                 "the window runs past closing"
    assert_empty warnings(build(timing: "window", start_time: "15:00", window_end_time: "17:00", duration_minutes: 60)), "#654: a window ending at closing is normal"
    assert_empty warnings(build(timing: "window", start_time: "13:00", window_end_time: "15:00", duration_minutes: 180)), "#654: arriving at 1 pm, the work is done by 4 pm"
    assert_equal [ "You're closed on Saturdays." ], warnings(build(scheduled_on: Date.new(2026, 11, 28), timing: "anytime"))
    as_business(@business) do
      Closure.create!(reason: "Thanksgiving", starts_on: Date.new(2026, 11, 26))
      Closure.create!(reason: "the staff lunch", starts_on: Date.new(2026, 11, 24), part_of_day: true, start_time: "12:00", end_time: "13:00")
    end
    assert_equal [ "You're closed for Thanksgiving." ], warnings(build(scheduled_on: Date.new(2026, 11, 26), timing: "anytime"))
    assert_equal [ "You're closed 12 pm–1 pm for the staff lunch." ], warnings(build(start_time: "11:30"))
    assert_empty warnings(build(start_time: "13:00"))
    @business.update!(weekly_hours: nil)
    assert_empty warnings(build(start_time: "22:00")), "no hours set, no hours warnings"
  end

  test "someone going is already on another visit then" do
    as_business(@business) { @other_job.visits.new(scheduled_on: Date.new(2026, 11, 24), timing: "window", start_time: "10:00", window_end_time: "11:00", duration_minutes: 60, assignee_ids: [ @tech.id ]).schedule!(by: @owner) }
    assert_equal [ "#{@tech.full_name} is on #{@other_job.number} Gutter cleaning then (10–11 am)." ], warnings(build)
    assert_empty warnings(build(start_time: "13:00")), "after the other visit ends (11 am + 1 h)"
    assert_empty warnings(build(assignee_ids: [ @owner.id ]))
    assert_empty warnings(build(timing: "anytime")), "an anytime visit doesn't overlap"
  end

  test "several days: one visit per day, skipping closed days if asked, in one go" do
    hours = OpeningHours.new(@business)
    assert_equal [ Date.new(2026, 11, 26), Date.new(2026, 11, 27), Date.new(2026, 11, 30) ],
                 Visit.plan_dates("2026-11-26", through: "2026-11-30", skip_closed: true, hours:), "Thu, Fri, then Mon"
    assert_equal [ Date.new(2026, 11, 26), Date.new(2026, 11, 27), Date.new(2026, 12, 3) ],
                 Visit.plan_dates("2026-11-26", extra: [ "2026-12-03", "", "2026-11-27", "nonsense" ])
    assert_equal Visit::MAX_DAYS + 1, Visit.plan_dates("2026-01-01", through: "9999-12-31").size, "stops early, however far the last day"
    assert_raises(Visit::BadDates) { Visit.plan_dates("2026-11-26", through: "2026-11-20") }
    assert_equal [ Date.new(2026, 11, 26) ], Visit.plan_dates("2026-11-26", extra: [ "Nov" ]), "only YYYY-MM-DD"

    visits = Visit.plan_dates("2026-11-24", through: "2026-11-26").map { build(scheduled_on: _1) }
    as_business(@business) { Visit.schedule_all!(visits, by: @owner) }
    assert_equal 3, as_business(@business) { @job.visits.count }
    assert_equal [ "You're on Spring cleanup (#{@job.number}): 3 days (Nov 24, Nov 25, and Nov 26), 9 am" ], as_business(@business) { Notification.where(user: @tech).pluck(:title) }
    several = warnings(build(scheduled_on: Date.new(2026, 11, 28), timing: "anytime"), build(scheduled_on: Date.new(2026, 11, 29), timing: "anytime"))
    assert_equal [ "Sat, Nov 28: You're closed on Saturdays.", "Sun, Nov 29: You're closed on Sundays." ], several
  end

  # #502: now is Mon, Nov 23, 10 am in New York.
  test "a time already passed, or a date more than 2 years away, warns; changing only who went on a past visit doesn't" do
    monday = Date.new(2026, 11, 23)
    assert_equal [ "That time has passed." ], warnings(build(scheduled_on: monday))
    assert_empty warnings(build(scheduled_on: monday, start_time: "09:50")), "starting just now: within 15 minutes"
    assert_equal [ "That time has passed." ], warnings(build(scheduled_on: monday, start_time: "09:40"))
    assert_equal [ "That time has passed." ], warnings(build(scheduled_on: monday, timing: "window", start_time: "08:00", window_end_time: "09:30"))
    assert_empty warnings(build(scheduled_on: monday, timing: "window", start_time: "09:00", window_end_time: "11:00")), "the latest arrival is still to come"
    assert_empty warnings(build(scheduled_on: monday, timing: "anytime")), "anytime today"
    assert_equal [ "That day has passed." ], warnings(build(scheduled_on: Date.new(2026, 11, 20), timing: "anytime"))
    assert_empty warnings(build(scheduled_on: Date.new(2028, 11, 23))), "2 years away to the day"
    assert_equal [ "That's more than 2 years away. Check the year." ], warnings(build(scheduled_on: Date.new(22026, 11, 24)))
    assert_equal [ "That's more than 2 years ago. Check the year." ], warnings(build(scheduled_on: Date.new(6, 11, 24)))
    assert_equal [ "Mon, Nov 16: That time has passed." ], warnings(build(scheduled_on: Date.new(2026, 11, 16)), build), "several days: only the past one"

    past = build(scheduled_on: Date.new(2026, 11, 20)).tap { |v| as_business(@business) { v.schedule!(by: @owner) } }
    as_business(@business) { past.reload.assign_attributes(assignee_ids: [ @owner.id ]) }
    assert_empty warnings(past), "logging who went, after the fact"
    as_business(@business) { past.assign_attributes(start_time: "10:00"); past.validate }
    assert_equal [ "That time has passed." ], warnings(past)
  end

  test "after a time zone change, changing only who went on a past visit still doesn't warn" do
    @business.update!(timezone: "Pacific/Honolulu")
    late = build(scheduled_on: Date.new(2026, 11, 20), start_time: "22:00").tap { |v| as_business(@business) { v.schedule!(by: @owner) } }
    @business.update!(timezone: "America/New_York") # keeps its clock time: 10 pm in New York, Nov 20 (#560)
    as_business(@business) do
      late = Visit.find(late.id)
      assert_equal Time.utc(2026, 11, 21, 3), late.starts_at
      late.assign_attributes(start_time: late.start_time, assignee_ids: [ @owner.id ]) # as the form sends it back
      late.validate
    end
    assert_equal [ "That's outside your hours (8 am–5 pm)." ], warnings(late), "only the hours: 10 pm in New York"

    as_business(@business) { late.assign_attributes(start_time: "21:00"); late.validate }
    assert_equal [ "That time has passed.", "That's outside your hours (8 am–5 pm)." ], warnings(late), "a new clock time is a change"
  end

  test "another business's visits never count as overlaps" do
    as_business(businesses(:two)) do
      BusinessUser.create!(business: businesses(:two), user: @tech, role: "technician")
      client = Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ])
      Job.create!(client:, title: "Theirs").visits.new(scheduled_on: Date.new(2026, 11, 24), timing: "exact", start_time: "09:00", assignee_ids: [ @tech.id ]).schedule!(by: nil)
    end
    assert_empty warnings(build)
  end

  test "completing a job tells the crew once about their upcoming visits, not past ones" do
    past = build(scheduled_on: Date.new(2026, 11, 20))
    later = [ build(scheduled_on: Date.new(2026, 11, 24)), build(scheduled_on: Date.new(2026, 11, 25)) ]
    as_business(@business) do
      Visit.schedule_all!([ past ], by: @owner)
      Visit.schedule_all!(later, by: @owner)
      Notification.delete_all
      @job.reload.cancel!(by: @owner, reason: "Moved away")
    end
    assert_equal [ "Spring cleanup (#{@job.number}) was cancelled: your 2 visits are cancelled" ], as_business(@business) { Notification.where(user: @tech).pluck(:title) }
  end

  test "the people going hear about visits they're put on, moved, taken off or cancelled" do
    travel_to Time.utc(2026, 11, 23, 15) # in 2026: from another year, the titles' dates name their year
    visit = build.tap { |v| as_business(@business) { v.schedule!(by: @owner) } }
    admin = member_with_role(:admin)
    as_business(@business) do
      visit.reschedule!({ scheduled_on: Date.new(2026, 11, 25), assignee_ids: [ @tech.id, admin.id ] }, by: @owner)
      visit.reschedule!({ assignee_ids: [ admin.id ] }, by: @owner)
      visit.cancel!(by: admin, reason: "Rain")
    end
    titles = ->(user) { as_business(@business) { Notification.where(user:).order(:id).map { [ _1.kind, _1.title, _1.path ] } } }
    job_path = "/admin/jobs/#{@job.uid}"
    mine = "/admin/my-day/visits/#{visit.uid}"
    assert_equal [ [ "visit_assigned", "You're on Spring cleanup (#{@job.number}): Tue, Nov 24 · 9 am", mine ],
                   [ "visit_changed", "Moved: Spring cleanup (#{@job.number}) is now Wed, Nov 25 · 9 am", mine ],
                   [ "visit_changed", "You're no longer on Spring cleanup (#{@job.number}) on Wed, Nov 25 · 9 am", "/admin/my-day" ] ], titles.(@tech)
    assert_equal [ [ "visit_assigned", "You're on Spring cleanup (#{@job.number}): Wed, Nov 25 · 9 am", job_path ] ], titles.(admin),
                 "an admin opens the job; the one who cancelled isn't told"
    assert_empty titles.(@owner), "the person making changes isn't notified"
  end

  test "#588: the assignment notice says whose it is, where, and what to know" do
    job = as_business(@business) do
      client = Client.create!(display_name: "Stonecraft LLC", contact_methods_attributes: [ { kind: "phone", value: "5550100102" } ],
                              properties_attributes: [ { address_line1: "9 Ridge Rd", city: "Asheville", billing: true } ])
      Job.create!(client:, property: client.properties.first, title: "Patio", instructions: "Side gate,\nback door")
    end
    as_business(@business) { build(job).schedule!(by: @owner) }
    notice = as_business(@business) { Notification.find_by!(user: @tech, kind: "visit_assigned") }
    assert_equal "You're on Patio (#{job.number}): Tue, Nov 24 · 9 am", notice.title
    assert_equal "Client: Stonecraft LLC · Address: 9 Ridge Rd, Asheville · Notes: Side gate, back door", notice.body
  end

  test "#588: assigned, taken off and put back, or moved and moved back, each tells the tech again" do
    visit = as_business(@business) { build.tap { _1.schedule!(by: @owner) } }
    titles = -> { as_business(@business) { Notification.where(user: @tech).order(:id).pluck(:title) } }
    as_business(@business) do
      visit.reload.reschedule!({ assignee_ids: [ @owner.id ] }, by: @owner, notify_client: false)
      visit.reload.reschedule!({ assignee_ids: [ @tech.id ] }, by: @owner, notify_client: false)
    end
    assert_equal 3, titles.().size, "on, off, on again"
    assert_match "You're on", titles.().last
    as_business(@business) do
      visit.reload.reschedule!({ start_time: "10:00" }, by: @owner, notify_client: false)
      visit.reload.reschedule!({ start_time: "09:00" }, by: @owner, notify_client: false)
    end
    assert_equal [ "Moved: Spring cleanup (#{@job.number}) is now Tue, Nov 24 · 10 am", "Moved: Spring cleanup (#{@job.number}) is now Tue, Nov 24 · 9 am" ], titles.().last(2)
  end
end
