require "test_helper"

# #518: finishing several of a job's visits at once, cancelling from Change visit, and saying
# that invited people can be booked once they accept.
class Admin::VisitScreensTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(timezone: "America/New_York", plan_overrides: { "limits" => { "team_members" => nil } })
    @owner = users(:one)
    @tech = member_with_role(:technician)
    as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      @job = Job.create!(client:, title: "Spring cleanup")
      @visits = [ 23, 24, 25 ].map { @job.visits.new(scheduled_on: Date.new(2026, 11, _1), timing: "anytime").tap { |visit| visit.schedule!(by: @owner) } }
    end
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  test "open visits can be ticked and marked done together" do
    get admin_job_path(@job)
    assert_select "form#visits-done[data-turbo-confirm=?] button", "Mark the checked visits done?", /Mark done/
    assert_select "[data-controller=check-all] form#visits-done button[data-check-all-target=submit]", 1, "Mark done waits for a tick"
    @visits.each do |visit|
      assert_select "#visit-#{visit.uid} label.check[for=?]", "tick-#{visit.uid}", text: "Select the visit on #{visit.when_label}" do
        assert_select "input[type=checkbox][name='visit_ids[]'][form=visits-done][data-check-all-target=box][value=?]", visit.uid
      end
    end

    patch complete_ticked_admin_job_visits_path(@job), params: { visit_ids: @visits.first(2).map(&:uid) }
    assert_redirected_to admin_job_path(@job, anchor: "visits")
    assert_equal "2 visits marked done.", flash[:notice]
    assert_equal %w[completed completed scheduled], @visits.map { _1.reload.status }
    assert_equal [ "completed" ], as_business(@business) { @visits.first.events.where(kind: "completed").pluck(:kind) }, "recorded as Mark completed is"

    get admin_job_path(@job)
    assert_select "#visits-done", 0, "one open visit left: its menu is enough"
    assert_select "input[name='visit_ids[]']", 0
  end

  test "ticking nothing, or visits already done, marks nothing, and says which" do
    patch complete_ticked_admin_job_visits_path(@job)
    assert_equal "Check the visits to mark done.", flash[:alert]
    patch complete_ticked_admin_job_visits_path(@job), params: { visit_ids: { "x" => @visits.last.uid } }
    assert_equal "Check the visits to mark done.", flash[:alert], "only a list of visits"

    as_business(@business) { @visits.first.complete!(by: @owner) }
    patch complete_ticked_admin_job_visits_path(@job), params: { visit_ids: [ @visits.first.uid ] }
    assert_equal "Nothing to mark: that visit is already done or cancelled.", flash[:alert]
    patch complete_ticked_admin_job_visits_path(@job), params: { visit_ids: @visits.map(&:uid) }
    assert_equal "2 visits marked done. 1 was already done or cancelled.", flash[:notice]
    assert_equal %w[completed], @visits.map { _1.reload.status }.uniq
  end

  test "a visit that can't be saved marks none of them done" do
    Visit.class_eval { alias_method :__complete!, :complete! }
    calls = 0
    Visit.define_method(:complete!) { |**kw| (calls += 1) == 2 ? raise(ActiveRecord::RecordInvalid, self) : __complete!(**kw) }
    patch complete_ticked_admin_job_visits_path(@job), params: { visit_ids: @visits.map(&:uid) }
    assert_redirected_to admin_job_path(@job, anchor: "visits")
    assert_match "Nothing was marked done", flash[:alert]
    assert_equal %w[scheduled], @visits.map { _1.reload.status }.uniq, "all or none"
  ensure
    Visit.class_eval { alias_method :complete!, :__complete!; remove_method :__complete! }
  end

  test "only people who schedule mark visits done together, and only this business's visits" do
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { patch complete_ticked_admin_job_visits_path(@job) }
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    theirs = as_business(businesses(:two)) do
      job = Job.create!(client: Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ]), title: "Theirs")
      job.visits.new(scheduled_on: Date.new(2026, 11, 24)).tap { _1.schedule!(by: nil) }
    end
    assert_not_found_across_businesses { patch complete_ticked_admin_job_visits_path(theirs.job), params: { visit_ids: [ theirs.uid ] } }
    patch complete_ticked_admin_job_visits_path(@job), params: { visit_ids: [ theirs.uid ] }
    assert_equal "Check the visits to mark done.", flash[:alert]
    assert_equal "scheduled", as_business(businesses(:two)) { theirs.reload.status }
  end

  test "Change visit has Cancel this visit, with the same box as the job page" do
    visit = @visits.first
    get edit_admin_job_visit_path(@job, visit)
    assert_select "button[data-action='modal#open']", "Cancel this visit"
    assert_select "a[href=?]", admin_job_path(@job), text: "Back to the job"
    assert_select "#visit-cancel-#{visit.uid} form[action=?]", cancel_admin_job_visit_path(@job, visit) do
      assert_select "input[name=reason]"
      assert_select "input[type=submit][value='Cancel visit']"
    end
    patch cancel_admin_job_visit_path(@job, visit), params: { reason: "Rain" }
    assert_redirected_to admin_job_path(@job, anchor: "visits")
    assert_equal [ "cancelled", "Rain" ], [ visit.reload.status, visit.cancel_reason ]
  end

  # #518 meets JOB-04 (#496): finishing every open visit at once tells the office once.
  test "marking all open visits done together tells the office once, and the job offers Complete" do
    office = member_with_role(:admin)
    patch complete_ticked_admin_job_visits_path(@job), params: { visit_ids: @visits.map(&:uid) }
    assert_equal "3 visits marked done.", flash[:notice]
    alerts = as_business(@business) { Notification.where(kind: "job_ready_to_invoice").to_a }
    assert_equal [ office.id ], alerts.map(&:user_id), "one alert, to the office member (not to the owner who did it)"
    assert_equal "All visits on #{@job.number} are done. Complete the job to bill it.", alerts.sole.title

    get admin_job_path(@job)
    assert_select "#job-visits-done", /All visits are done. Complete the job/
  end

  test "waiting invitations for people who work visits are named on the visit form" do
    get new_admin_job_visit_path(@job)
    assert_select "#invited-crew-hint", 0
    as_business(@business) do
      Invitation.create!(email: "casey@example.com", role: "technician", invited_by: @owner)
      Invitation.create!(email: "sam@example.com", role: "technician", invited_by: @owner)
      Invitation.create!(email: "gone@example.com", role: "technician", invited_by: @owner).update!(revoked_at: Time.current)
    end
    get new_admin_job_visit_path(@job)
    assert_select "fieldset[aria-describedby=crew-hints] #crew-hints #invited-crew-hint", "2 people you invited haven't joined yet. You can book them once they accept."
    get edit_admin_job_visit_path(@job, @visits.first)
    assert_select "#invited-crew-hint", /2 people you invited/
  end

  test "with one person who works visits and an invitation waiting, both are said" do
    as_business(@business) { BusinessUser.find_by!(user: @tech).deactivate! }
    as_business(@business) { Invitation.create!(email: "casey@example.com", role: "technician", invited_by: @owner) }
    get new_admin_job_visit_path(@job)
    assert_select "#crew-hints" do
      assert_select "#sole-crew-hint", "You're the only one on the team who works visits."
      assert_select "#invited-crew-hint", "1 person you invited hasn't joined yet. You can book them once they accept."
    end
  end

  # #560's zone change (clock times kept, a window a spring-forward would close keeps its length)
  # meets #518's Mark done and JOB-04's Complete: each visit saves again without its times moving.
  test "after a time zone change, spring-forward window visits can be marked done together and the job completed" do
    @business.update!(timezone: "Asia/Tokyo")
    night = Date.new(2027, 3, 14) # 2 am doesn't happen in New York that night
    job, windows = as_business(@business) do
      job = Job.create!(client: @job.client, title: "Night pump-out")
      [ job, Array.new(4) { job.visits.new(scheduled_on: night, timing: "window", start_time: "02:00", window_end_time: "03:00").tap { _1.schedule!(by: @owner) } } ]
    end
    patch admin_business_path, params: { business: { timezone: "America/New_York" } }
    assert_select "#booked-visits-review" # #584: listed first, then confirmed
    patch admin_business_path, params: { business: { timezone: "America/New_York" }, confirm_visits: css_select("input[name=confirm_visits]").first["value"] }
    assert_equal [ [ Time.utc(2027, 3, 14, 7), Time.utc(2027, 3, 14, 8) ] ] * 4, windows.map { [ _1.reload.starts_at, _1.window_ends_at ] }, "3–4 am EDT"

    travel_to Time.utc(2027, 3, 14, 9) do
      as_business(@business) { windows.last.start!(by: @owner) }
      patch complete_ticked_admin_job_visits_path(job), params: { visit_ids: windows.first(2).map(&:uid) }
      assert_equal "2 visits marked done.", flash[:notice]

      patch complete_admin_job_path(job), params: { visits: { windows[2].uid => "not_needed" } } # #643: dated today, so ticked Done unless changed
      assert_equal "Job #{job.number} completed.", flash[:notice]
    end
    assert_equal "completed", job.reload.status
    assert_equal %w[completed completed cancelled completed], windows.map { _1.reload.status }, "the one marked not needed is cancelled; the one under way is done"
    assert windows.all? { _1.starts_at == Time.utc(2027, 3, 14, 7) && _1.window_ends_at == Time.utc(2027, 3, 14, 8) }, "no time moved"
  end
end
