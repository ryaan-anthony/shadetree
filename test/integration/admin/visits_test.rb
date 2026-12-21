require "test_helper"

# JOB-02: scheduling, moving, reassigning, cancelling and finishing visits from the job page.
class Admin::VisitsTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 11, 23, 15) # the visits below are still to come (#502 warns about past ones)
    @business = businesses(:one)
    @business.update!(timezone: "America/New_York")
    @tech = member_with_role(:technician)
    as_business(@business) do
      maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      @job = Job.create!(client: maria, title: "Spring cleanup")
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def schedule(**fields)
    post admin_job_visits_path(@job), params: { visit: { scheduled_on: "2026-11-24", timing: "window", start_time: "08:00", window_end_time: "10:00",
                                                           duration_hours: "2", assignee_ids: [ "", @tech.id ], instructions: "Gate code 4417" }.merge(fields) }
  end

  def visits = as_business(@business) { @job.visits.in_order.to_a }
  def book(day) = as_business(@business) { @job.visits.new(scheduled_on: Date.iso8601(day), timing: "anytime", assignee_ids: [ @tech.id ]).tap { _1.schedule!(by: users(:one)) } }

  test "after the business changes time zone, a visit keeps its clock time and saving only the crew keeps it" do
    @business.update!(timezone: "Pacific/Honolulu")
    schedule(scheduled_on: "2026-12-05", timing: "exact", start_time: "22:00", assignee_ids: [ "" ])
    visit = visits.first
    patch admin_business_path, params: { business: { timezone: "America/New_York" } }
    assert_select "#booked-visits-review" # #584: listed first, then confirmed
    patch admin_business_path, params: { business: { timezone: "America/New_York" }, confirm_visits: css_select("input[name=confirm_visits]").first["value"] }
    assert_equal Time.utc(2026, 12, 6, 3), visit.reload.starts_at, "10 pm in New York, the same date"

    get edit_admin_job_visit_path(@job, visit)
    assert_select "input[name='visit[start_time]'][value='22:00']"
    patch admin_job_visit_path(@job, visit), params: { visit: { scheduled_on: "2026-12-05", timing: "exact", start_time: "22:00", window_end_time: "",
                                                                duration_hours: "2", assignee_ids: [ "", @tech.id ], lock_version: visit.lock_version } }
    assert_redirected_to admin_job_path(@job)
    assert_equal [ Time.utc(2026, 12, 6, 3), [ @tech.id ] ], as_business(@business) { [ visit.reload.starts_at, visit.assignments.map(&:user_id) ] }
  end

  test "only Owners and Admins schedule, and another business's jobs and visits aren't found" do
    @business.update!(plan_overrides: { "limits" => { "team_members" => nil } }) # the matrix's people fit (#579)
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { get new_admin_job_visit_path(@job) }
    assert_permission_matrix(owner: true, admin: true, technician: false) { schedule }
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
    theirs = as_business(businesses(:two)) do
      client = Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ])
      job = Job.create!(client:, title: "Theirs")
      job.visits.new(scheduled_on: Date.new(2026, 11, 24)).schedule!(by: nil)
    end
    assert_not_found_across_businesses { get new_admin_job_visit_path(theirs.job) }
    assert_not_found_across_businesses { patch cancel_admin_job_visit_path(theirs.job, theirs) }
    visit = (schedule && visits.first)
    assert_not_found_across_businesses { patch cancel_admin_job_visit_path(theirs.job, visit) }
  end

  test "scheduling a visit from the job page" do
    get admin_job_path(@job)
    # PLT-29 (owner, 2026-12-19): with nothing booked it's the header's, and the card says so.
    assert_select ".page-head a[href=?]", new_admin_job_visit_path(@job), /Schedule visit/
    assert_select "#visits a[href=?]", new_admin_job_visit_path(@job), count: 0
    assert_select "#visits", /Schedule visit, at the top, books the first one/
    get new_admin_job_visit_path(@job)
    assert_select "input#timing-window[checked]"
    assert_select "input[name='visit[duration_hours]'][value='1']"
    assert_select "input[name='visit[assignee_ids][]'][value=?]", @tech.id.to_s

    schedule
    assert_redirected_to admin_job_path(@job)
    visit = visits.sole
    assert_equal [ Date.new(2026, 11, 24), Time.utc(2026, 11, 24, 13), 120, [ @tech ], "Gate code 4417", users(:one) ],
                 [ visit.scheduled_on, visit.starts_at, visit.duration_minutes, as_business(@business) { visit.assignees.to_a }, visit.instructions, visit.created_by ]
    assert_equal "scheduled", @job.reload.status
    follow_redirect!
    assert_select "#visit-#{visit.uid}", /Tue, arrive 8–10 am.*About 2 h.*#{@tech.full_name}.*Gate code 4417/m
    assert_select "#visit-cancel-#{visit.uid} input[name=reason]", 1, "cancelling asks for a reason"
  end

  test "mistakes are shown on the form" do
    schedule(window_end_time: "07:00", duration_hours: "0")
    assert_response :unprocessable_content
    assert_select ".error-text", /must be after the window starts/
    assert_select ".error-text", /between 5 minutes and 24 hours/
    assert_empty visits
  end

  test "rescheduling and reassigning, with the history" do
    schedule
    visit = visits.sole
    patch admin_job_visit_path(@job, visit), params: { visit: { scheduled_on: "2026-11-26", timing: "exact", start_time: "13:00", assignee_ids: [ "" ], lock_version: visit.lock_version } }
    assert_redirected_to admin_job_path(@job)
    visit.reload
    assert_equal [ Date.new(2026, 11, 26), "exact", Time.utc(2026, 11, 26, 18) ], [ visit.scheduled_on, visit.timing, visit.starts_at ]
    assert_empty as_business(@business) { visit.assignees.to_a }
    get admin_job_path(@job)
    assert_select "#visit-#{visit.uid} details", /Moved from Tue, Nov 24, 2026 · Arrive 8–10 am to Thu, Nov 26, 2026 · 1 pm.*Removed #{@tech.full_name}/m

    patch admin_job_visit_path(@job, visit), params: { visit: { scheduled_on: "2026-11-27", lock_version: 0 } }
    assert_redirected_to edit_admin_job_visit_path(@job, visit)
    assert_match "changed in another tab", flash[:alert]
  end

  test "cancel, restore, and mark done" do
    schedule
    visit = visits.sole
    patch cancel_admin_job_visit_path(@job, visit), params: { reason: "Rain" }
    assert_equal [ "cancelled", "Rain", "unscheduled" ], [ visit.reload.status, visit.cancel_reason, @job.reload.status ]
    patch restore_admin_job_visit_path(@job, visit)
    assert_equal "scheduled", visit.reload.status
    patch complete_admin_job_visit_path(@job, visit)
    assert_equal [ "completed", "in_progress" ], [ visit.reload.status, @job.reload.status ]
    patch cancel_admin_job_visit_path(@job, visit)
    assert_match "already completed", flash[:alert]
  end

  # JOB-04 (#496): the job doesn't complete itself; its page says what's next, with Complete.
  test "once every visit is done, a banner offers Complete; visits a completed job closed read as not needed" do
    schedule
    schedule(scheduled_on: "2026-11-25")
    first, second = visits
    get admin_job_path(@job)
    assert_select "#job-visits-done", count: 0
    patch complete_admin_job_visit_path(@job, first)
    get admin_job_path(@job)
    assert_select "#job-visits-done", count: 0, message: "one visit still to happen"
    patch complete_admin_job_visit_path(@job, second)
    get admin_job_path(@job)
    assert_select "#job-visits-done", /All visits are done. Complete the job/ do
      assert_select "button[aria-haspopup=dialog]", /Complete/
    end
    assert_select "#job-complete", count: 1, message: "one Complete, in the banner"
    assert_match "Confirm what was done and which visits happened", response.body, "the Complete box asks about visits (#496, #643)"
    assert_equal "in_progress", @job.reload.status

    schedule(scheduled_on: "2026-11-30")
    get admin_job_path(@job)
    assert_select "#job-visits-done", count: 0, message: "more booked"
    patch complete_admin_job_path(@job)
    follow_redirect!
    assert_select "#job-visits-done", count: 0
    assert_select ".list li", text: /Cancelled: “Job completed”/, count: 0
    assert_select ".list li", /Not needed: job completed/
    assert_select "[data-status='visit:cancelled']", "Not needed"
  end

  # #643 (Dale): nobody tapped Start; completing the job marks the visits that happened done.
  test "Complete lists open visits: today or earlier ticked Done, later ones not needed; each can be changed" do
    book("2026-11-20") # past, never started
    book("2026-11-23") # today
    book("2026-11-30") # later
    book("2026-12-02") # later, ticked by hand
    past, today, later, extra = visits
    get admin_job_path(@job)
    assert_select "#job-complete-visits" do
      assert_select "input[type=checkbox][name='visits[#{past.uid}]'][checked]"
      assert_select "input[type=checkbox][name='visits[#{today.uid}]'][checked]"
      assert_select "input[type=checkbox][name='visits[#{later.uid}]']:not([checked])"
      assert_select "input[type=hidden][name='visits[#{later.uid}]'][value=not_needed]"
    end
    patch complete_admin_job_path(@job), params: { visits: { past.uid => "done", today.uid => "not_needed", later.uid => "not_needed", extra.uid => "done",
                                                             "not-this-job" => "done" } } # only the job's own visits are read
    assert_redirected_to admin_job_path(@job)
    assert_equal "completed", @job.reload.status
    statuses = visits.to_h { [ _1.id, [ _1.status, _1.started_at, _1.completed_at.present? ] ] }
    assert_equal [ "completed", nil, true ], statuses[past.id], "done now, with no start time"
    assert_equal "cancelled", statuses[today.id][0], "changed by hand"
    assert_equal "cancelled", statuses[later.id][0]
    assert_equal "completed", statuses[extra.id][0], "changed by hand"
    get admin_job_path(@job)
    assert_select ".list li", /Not needed: job completed/
  end

  test "a technician can't complete a job; without choices the defaults apply" do
    book("2026-11-20")
    book("2026-11-30")
    past, later = visits
    assert_permission_matrix(technician: false) { patch complete_admin_job_path(@job) }
    assert_equal "scheduled", past.reload.status
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
    patch complete_admin_job_path(@job)
    assert_equal [ "completed", "cancelled" ], [ past.reload.status, later.reload.status ]
  end

  test "a visit cancelled by hand with the reason \"Job completed\" still reads as cancelled" do
    schedule
    patch cancel_admin_job_visit_path(@job, visits.sole), params: { reason: "Job completed" }
    get admin_job_path(@job)
    assert_select ".list li", /Cancelled: “Job completed”/
    assert_select "[data-status='visit:cancelled']", "Cancelled"
  end

  test "the visit form says where its instructions show" do
    get new_admin_job_visit_path(@job)
    assert_select ".help", /Shown on this visit for the people going/
  end

  test "the job list offers to schedule jobs that need it" do
    get admin_jobs_path(filter: "unscheduled")
    assert_select "#job-#{@job.uid} a[href=?]", new_admin_job_visit_path(@job), "Schedule"
    assert_select "#job-#{@job.uid}-row a[href=?][aria-label='Schedule #{@job.number}']", new_admin_job_visit_path(@job), 1, "on phones too"
    as_business(@business) { @job.complete!(by: nil) }
    post admin_job_visits_path(@job), params: { visit: { scheduled_on: "2026-11-24", timing: "anytime" } }
    assert_match "Reopen it to schedule visits", flash[:alert]
    get new_admin_job_visit_path(@job)
    assert_redirected_to admin_job_path(@job)
  end
end
