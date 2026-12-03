require "test_helper"

# JOB-11: timers and time from My day (hours, never money), the job page's time per visit and
# person with history, own-versus-office rights, the invoice lock, roles, tenancy and the settings.
class Admin::TimeTrackingTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    @marcus = member_with_role(:technician).tap { _1.update!(first_name: "Marcus", last_name: "Diaz") }
    @riley = member_with_role(:technician).tap { _1.update!(first_name: "Riley", last_name: "Ng") }
    as_business(@business) do
      @business.update!(technicians_see_prices: true) # even then, time shows hours only
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ],
                              properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      @job = Job.create!(client:, property: client.properties.first, title: "Pruning")
      @pruning = @job.line_items.create!(name: "Pruning", quantity: 5, unit: "hour", unit_price: "80")
      @visit = @job.visits.new(scheduled_on: @business.today, timing: "anytime", assignee_ids: [ @marcus.id, @riley.id ]).tap { _1.schedule!(by: @owner) }
    end
  end

  def as(user)
    sign_in user
    post switch_admin_business_path, params: { business: @business.uid }
    yield
  ensure
    sign_out user
  end

  def typed(user, from, to, by: user)
    as_business(@business) { TimeTracking.add!(@visit.reload, user:, by:, started_at: @business.local_time(@business.today - 1, from), stopped_at: @business.local_time(@business.today - 1, to)) }
  end

  def form(from, to, **extra) = { time_entry: { date: (@business.today - 1).iso8601, start: from, stop: to, visit: @visit.uid, job_line_item_id: @pruning.id }.merge(extra) }

  test "starting the visit starts my timer (ticked); Stop stops it; My day shows it running; hours, not money" do
    as(@marcus) do
      get admin_my_visit_path(@visit)
      assert_select "#visit-start input[name=timer][checked]"
      patch start_admin_my_visit_path(@visit), params: { timer: "1" }
      get admin_my_day_path
      assert_select "#my-running-timer", /Timer running/
      assert_select "#my-visit-time-#{@visit.uid}", /Timer running/
      get admin_my_visit_path(@visit)
      assert_select "#visit-time button", /Stop timer/
      assert_select "#visit-time", text: /\$/, count: 0
      delete admin_my_visit_timer_path(@visit)
      assert_match "Timer stopped", flash[:notice]
    end
    as(@riley) do
      post admin_my_visit_timer_path(@visit) # teammates start their own
      assert_equal "Timer started.", flash[:notice]
    end
    assert_equal [ @riley.id ], as_business(@business) { TimeEntry.running.pluck(:user_id) }
  end

  test "a member adds and edits their own time; the history shows; someone else's isn't found" do
    as(@marcus) do
      get new_admin_time_entry_path(visit: @visit.uid, back: "visit")
      assert_response :success
      post admin_time_entries_path, params: form("09:00", "12:41").merge(back: "visit")
      assert_redirected_to admin_my_visit_path(@visit, anchor: "visit-time")
      get admin_my_visit_path(@visit)
      assert_select "#visit-time-totals", /3h 41m → 3.75 h/
      assert_select "#hours_#{@pruning.id}", /3.75 h/
      entry = as_business(@business) { TimeEntry.sole }
      patch admin_time_entry_path(entry), params: form("09:00", "13:00").merge(back: "visit")
      get admin_my_visit_path(@visit)
      assert_select "#visit-time-entries details", /Changed by Marcus Diaz.*was 9:00 am – 12:41 pm/m
      post admin_time_entries_path, params: form("12:30", "14:00").merge(back: "visit")
      assert_match "overlaps another entry", flash[:notice]
    end
    theirs = typed(@riley, "09:00", "10:00")
    as(@marcus) do
      get admin_my_visit_path(@visit)
      assert_select "#visit-time", text: /Riley/, count: 0 # a member sees only their own time
      get edit_admin_time_entry_path(theirs)
      assert_response :not_found
      patch admin_time_entry_path(theirs), params: form("09:00", "11:00")
      assert_response :not_found
    end
    assert_equal 1, as_business(@business) { WorkEntry.where(user: @riley).sum(:quantity).to_i }
  end

  test "the office sees everyone's time per visit and person, adds and edits anyone's" do
    typed(@marcus, "09:00", "12:41")
    as(@owner) do
      get admin_job_path(@job)
      assert_select "#job-time-groups", /Marcus Diaz\s*3h 41m → 3.75 h/
      post admin_time_entries_path, params: form("09:00", "10:00", user_id: @riley.id)
      assert_redirected_to admin_job_path(@job, anchor: "job-time")
      entry = as_business(@business) { TimeEntry.find_by!(user: @riley) }
      patch admin_time_entry_path(entry), params: form("09:00", "10:30")
      get admin_job_path(@job)
      assert_select "#job-time-groups", /Riley Ng\s*1h 30m → 1.5 h/
      assert_select "#job-time-groups details", /Changed by .*was 9:00 am – 10:00 am/m
      assert_select "#job-lines", /Marcus 3.75, Riley 1.5/
      delete admin_time_entry_path(entry)
      get admin_job_path(@job)
      assert_select "#job-time-removed", /Removed \(1\)/
    end
  end

  test "billed time is locked for everyone until the invoice is voided" do
    entry = typed(@marcus, "09:00", "14:00")
    invoice = as_business(@business) do
      @job.reload.complete!(by: @owner)
      WorkBilling.bill_job!(@job.reload, by: @owner).tap { _1.mark_sent!(by: @owner, channel: "link") }
    end
    as(@owner) do
      get admin_job_path(@job)
      assert_select "#job-time a", text: "Edit", count: 0
      patch admin_time_entry_path(entry), params: form("09:00", "15:00")
      assert_select "[role=alert]", /billed on #{invoice.number}/
    end
    as(@marcus) do
      post admin_time_entries_path, params: form("15:00", "16:00")
      assert_response :unprocessable_entity
    end
    as_business(@business) { invoice.reload.void!(reason: "Hours", by: @owner) }
    as(@owner) do
      patch admin_time_entry_path(entry), params: form("09:00", "15:00")
      assert_redirected_to admin_job_path(@job, anchor: "job-time")
    end
    assert_equal 5, as_business(@business) { @pruning.reload.quantity.to_i }, "capped at the estimate (no quote: the extra isn't billed)"
  end

  test "roles and tenancy: another business's entries and visits aren't found; settings for those who manage them" do
    entry = typed(@marcus, "09:00", "10:00")
    other = member_with_role(:technician)
    as(other) do
      post admin_my_visit_timer_path(@visit)
      assert_response :not_found
      get edit_admin_time_entry_path(entry)
      assert_response :not_found
      get new_admin_time_entry_path(visit: @visit.uid)
      assert_response :not_found
    end
    theirs = as_business(businesses(:two)) do
      client = Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ])
      job = Job.create!(client:, title: "Theirs")
      visit = job.visits.new(scheduled_on: businesses(:two).today, assignee_ids: []).tap { _1.schedule!(by: nil) }
      TimeEntry.create!(job:, visit:, user: users(:two), started_at: 2.hours.ago, stopped_at: 1.hour.ago, source: "typed")
    end
    as(@owner) do
      assert_not_found_across_businesses { get edit_admin_time_entry_path(theirs) }
      assert_not_found_across_businesses { patch admin_time_entry_path(theirs), params: form("09:00", "10:00") }
      assert_not_found_across_businesses { delete admin_time_entry_path(theirs) }
      assert_not_found_across_businesses { post admin_my_visit_timer_path(theirs.visit) }
    end
    assert_permission_matrix(owner: true, admin: true, technician: false) do
      patch admin_business_path(tab: "documents"), params: { business: { time_rounding_minutes: "6", time_over_estimate: "bill_actual" } }
    end
    assert_equal [ 6, "bill_actual" ], as_business(@business) { @business.reload.slice(:time_rounding_minutes, :time_over_estimate).values }
  end

  test "Settings → Jobs shows the time tracking choices" do
    as(@owner) do
      get edit_admin_business_path(tab: "documents")
      assert_select "#time-tracking-settings select[name='business[time_rounding_minutes]'] option", 6
      assert_select "#time-tracking-settings input[type=radio][name='business[time_over_estimate]']", 2
      patch admin_business_path(tab: "documents"), params: { business: { time_rounding_minutes: "7" } }
      assert_response :unprocessable_content
    end
  end

  test "the job page rounds per person per hourly item; Complete says hours past the estimate won't be billed off a quote; the office can't type tracked hours" do
    mulch = as_business(@business) { @job.line_items.create!(name: "Mulching", quantity: 1, unit: "hour", unit_price: "60") }
    as_business(@business) do
      TimeTracking.add!(@visit.reload, user: @marcus, by: @marcus, started_at: @business.local_time(@business.today - 1, "08:00"), stopped_at: @business.local_time(@business.today - 1, "08:08"))
      TimeTracking.add!(@visit.reload, user: @marcus, by: @marcus, started_at: @business.local_time(@business.today - 1, "09:00"), stopped_at: @business.local_time(@business.today - 1, "09:08"), line: mulch)
    end
    typed(@riley, "08:00", "15:00") # 7 h on a 5 h line not from a quote
    as(@owner) do
      get admin_job_path(@job)
      assert_select "#job-time-groups", /Marcus Diaz\s*Pruning 8m → 0.25 h, Mulching 8m → 0.25 h/
      assert_select "#job-time-cap-note", /won't be billed/
      assert_select "#done_over_#{@pruning.id}", /2.25 h past the estimate: won.t be billed/
      assert_select "#work-log-correct input[name^='log[#{@pruning.id}-']", count: 0
      patch work_log_admin_job_path(@job), params: { log: { "#{@pruning.id}-#{@riley.id}-#{@visit.id}" => "9" } }
    end
    assert_equal 7, as_business(@business) { WorkEntry.where(job_line_item_id: @pruning.id, user: @riley).sum(:quantity).to_i }, "tracked hours aren't corrected by typing"
  end
end
