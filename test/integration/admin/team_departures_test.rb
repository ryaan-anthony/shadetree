require "test_helper"

# #583: deactivating someone with open visits asks what happens to them (reassign or leave
# unassigned); unassigned visits show under "Not assigned"; finished work keeps their name; the
# person now on a visit is notified. Archiving a location moves members' defaults to the main one
# and says whose. #579: reactivating is checked against the plan under the business's lock.
class Admin::TeamDeparturesTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 11, 24, 15)
    @business = businesses(:one)
    @business.update!(timezone: "America/New_York", plan_overrides: { "limits" => { "team_members" => nil } })
    @owner = users(:one)
    @leaving = member_with_role(:technician)
    @staying = member_with_role(:technician)
    as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      @job = Job.create!(client:, title: "Spring cleanup")
      @alone = book(Date.new(2026, 11, 30), [ @leaving ])
      @shared = book(Date.new(2026, 12, 1), [ @leaving, @staying ])
      @done = book(Date.new(2026, 11, 24), [ @leaving ])
      @done.complete!(by: @owner)
    end
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def book(on, crew) = @job.visits.new(scheduled_on: on, assignee_ids: crew.map(&:id)).tap { _1.schedule!(by: @owner) }
  def member(user) = @business.business_users.find_by!(user:)
  def crew(visit) = as_business(@business) { visit.reload.assignments.map(&:user_id).sort }

  test "Deactivate first lists their open visits; leaving them unassigned puts the lone one under Not assigned" do
    get admin_team_path
    assert_select "#member-#{member(@leaving).uid} a[href=?]", deactivation_admin_member_path(member(@leaving)), text: "Deactivate"

    patch deactivate_admin_member_path(member(@leaving)) # no answer yet: asked first
    assert_redirected_to deactivation_admin_member_path(member(@leaving))
    assert member(@leaving).active?

    get deactivation_admin_member_path(member(@leaving))
    assert_response :success
    assert_select "#open-visits li", 2
    assert_select "#open-visits-summary", /is on 2 visits/
    assert_select "select#reassign_to option", 2 # the owner and the one staying

    patch deactivate_admin_member_path(member(@leaving)), params: { open_visits: "unassign" }
    assert_redirected_to admin_team_path
    assert_equal "Technician no longer has access and is off 2 open visits. 1 visit has nobody on it now: find it under Not assigned on the schedule.", flash[:notice]
    assert_not member(@leaving).active?
    assert_equal [ [], [ @staying.id ], [ @leaving.id ] ], [ crew(@alone), crew(@shared), crew(@done) ] # finished work keeps their name

    get admin_schedule_path(view: "week", date: "2026-11-30")
    assert_select "span", text: "1 visit" # Not assigned's count
  end

  test "giving their visits to someone else notifies that person, and records it on each visit" do
    before = as_business(@business) { Notification.where(user: @leaving).count }
    patch deactivate_admin_member_path(member(@leaving)), params: { open_visits: "reassign", reassign_to: member(@staying).uid }
    assert_equal "Technician no longer has access. Their 2 open visits are now Technician's. Technician was notified.", flash[:notice]
    assert_equal [ [ @staying.id ], [ @staying.id ] ], [ crew(@alone), crew(@shared) ]
    as_business(@business) do
      assert_equal 1, Notification.where(user: @staying, kind: "visit_assigned").where("title LIKE ?", "You're on Spring cleanup%Nov 30%").count # the one they weren't on
      assert_equal before, Notification.where(user: @leaving).count, "they have no access any more"
      assert_equal "reassigned", @alone.events.last.kind
    end
  end

  test "reassigning needs a choice, and only to someone active in this business" do
    stranger = businesses(:two).business_users.first
    patch deactivate_admin_member_path(member(@leaving)), params: { open_visits: "reassign", reassign_to: stranger.uid }
    assert_redirected_to deactivation_admin_member_path(member(@leaving))
    assert_equal "Choose who takes over their visits.", flash[:alert]
    assert member(@leaving).active?
  end

  test "a technician can't open the page; another business's member isn't found" do
    sign_in @staying
    get deactivation_admin_member_path(member(@leaving))
    assert_response :forbidden
    sign_in @owner
    assert_not_found_across_businesses { get deactivation_admin_member_path(businesses(:two).business_users.first) }
  end

  test "changing a visit's crew says who was notified (R3-17)" do
    patch admin_job_visit_path(@job, @alone), params: { visit: { assignee_ids: [ @staying.id ] } }
    assert_match "Technician and Technician were notified.", flash[:notice]

    # Only people who are actually told are named: not someone who has left (kept on it from before #583).
    member(@leaving).update!(active: false)
    patch admin_job_visit_path(@job, @shared), params: { visit: { assignee_ids: [ @owner.id ] } }
    assert_match(/Visit saved: [^.]+\. Technician was notified\.\z/, flash[:notice]) # @staying, taken off; not @leaving
  end

  test "reactivating is refused when the plan has no free place (#579)" do
    member(@leaving).deactivate!(by: @owner, reassign_to: member(@staying))
    @business.update!(plan_overrides: { "limits" => { "team_members" => 2 } }) # owner and one technician already over
    patch reactivate_admin_member_path(member(@leaving))
    assert_match "Your Free plan includes 2 people", flash[:alert]
    assert_not member(@leaving).active?

    @business.update!(plan_overrides: { "limits" => { "team_members" => 4 } })
    patch reactivate_admin_member_path(member(@leaving))
    assert member(@leaving).active?
  end

  test "archiving a location moves its members' defaults to the main location and names them (R3-23)" do
    @business.update!(plan_overrides: { "limits" => { "team_members" => nil }, "features" => { "locations" => true } })
    branch = as_business(@business) { Location.create!(name: "North Branch") }
    member(@leaving).update!(default_location: branch)
    patch archive_admin_location_path(branch)
    assert_equal "North Branch archived. Its quotes, jobs and invoices stay as they are. New documents from Technician now start at #{@business.primary_location.name}.", flash[:notice]
    assert_equal @business.primary_location, as_business(@business) { member(@leaving).reload.default_location }
  end
end
