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
    assert_select "form#visits-done[data-turbo-confirm=?] button", "Mark the ticked visits done?", /Mark done/
    @visits.each { assert_select "#visit-#{_1.uid} input[type=checkbox][name='visit_ids[]'][form=visits-done][value=?]", _1.uid }

    patch complete_ticked_admin_job_visits_path(@job), params: { visit_ids: @visits.first(2).map(&:uid) }
    assert_redirected_to admin_job_path(@job, anchor: "visits")
    assert_equal "2 visits marked done.", flash[:notice]
    assert_equal %w[completed completed scheduled], @visits.map { _1.reload.status }
    assert_equal [ "completed" ], as_business(@business) { @visits.first.events.where(kind: "completed").pluck(:kind) }, "recorded as Mark completed is"

    get admin_job_path(@job)
    assert_select "#visits-done", 0, "one open visit left: its menu is enough"
    assert_select "input[name='visit_ids[]']", 0
  end

  test "ticking nothing, or visits already done, marks nothing" do
    patch complete_ticked_admin_job_visits_path(@job)
    assert_equal "Tick the visits to mark done.", flash[:alert]
    as_business(@business) { @visits.first.complete!(by: @owner) }
    patch complete_ticked_admin_job_visits_path(@job), params: { visit_ids: [ @visits.first.uid ] }
    assert_equal "Tick the visits to mark done.", flash[:alert]
    patch complete_ticked_admin_job_visits_path(@job), params: { visit_ids: { "x" => @visits.last.uid } }
    assert_equal "Tick the visits to mark done.", flash[:alert], "only a list of visits"
    assert_equal "scheduled", @visits.last.reload.status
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
    assert_equal "Tick the visits to mark done.", flash[:alert]
    assert_equal "scheduled", as_business(businesses(:two)) { theirs.reload.status }
  end

  test "Change visit has Cancel this visit, with the same box as the job page" do
    visit = @visits.first
    get edit_admin_job_visit_path(@job, visit)
    assert_select "button[data-action='modal#open']", "Cancel this visit"
    assert_select "#visit-cancel-#{visit.uid} form[action=?]", cancel_admin_job_visit_path(@job, visit) do
      assert_select "input[name=reason]"
      assert_select "input[type=submit][value='Cancel visit']"
    end
    patch cancel_admin_job_visit_path(@job, visit), params: { reason: "Rain" }
    assert_redirected_to admin_job_path(@job, anchor: "visits")
    assert_equal [ "cancelled", "Rain" ], [ visit.reload.status, visit.cancel_reason ]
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
    assert_select "#invited-crew-hint", "2 invitations are waiting. They can be booked once they accept."
    get edit_admin_job_visit_path(@job, @visits.first)
    assert_select "#invited-crew-hint", /2 invitations are waiting/
  end

  test "with one person who works visits and an invitation waiting, the invitation is named instead" do
    as_business(@business) { BusinessUser.find_by!(user: @tech).deactivate! }
    as_business(@business) { Invitation.create!(email: "casey@example.com", role: "technician", invited_by: @owner) }
    get new_admin_job_visit_path(@job)
    assert_select "#invited-crew-hint", "1 invitation is waiting. They can be booked once they accept."
    assert_select "#sole-crew-hint", 0
  end
end
