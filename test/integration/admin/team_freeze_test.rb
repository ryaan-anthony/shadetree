require "test_helper"

# #579: while a business has more people (with pending invitations) than its plan includes, new
# quotes can't be sent and new visits can't be booked. Work already under way keeps going: a visit
# in progress is finished and the job completed and invoiced; a quote sent before the freeze is
# approved and its job made, with booking waiting and the reason shown. Room on the team (or an
# upgrade) clears it at once.
class Admin::TeamFreezeTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    travel_to Time.utc(2026, 11, 24, 15)
    @business = businesses(:one)
    @business.update!(email: "office@example.com", timezone: "America/New_York", plan_overrides: { "limits" => { "team_members" => nil } })
    @owner = users(:one)
    @tech = member_with_role(:technician)
    @extra = member_with_role(:technician)
    as_business(@business) do
      @maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ],
                              properties_attributes: [ { address_line1: "12 Elm St", billing: true } ])
      @job = Job.create!(client: @maria, property: @maria.properties.first, title: "Gutter clean")
      @job.line_items.create!(name: "Gutters", quantity: 1, unit_price: "80", position: 0)
      @visit = @job.visits.new(scheduled_on: Date.new(2026, 11, 24), assignee_ids: [ @tech.id ]).tap { _1.schedule!(by: @owner) }
      @visit.start!(by: @tech)
      @sent = quote_for("Before the freeze").tap { _1.mark_sent!(by: @owner, channel: "link") }
      @draft = quote_for("Spring cleanup")
    end
    # Free (2 people) with 3: over, and nobody removed (Shadetree's own limit isn't a downgrade).
    @business.update!(plan_overrides: {})
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def quote_for(title)
    quote = Quote.start(client: @maria, created_by: @owner)
    quote.title = title
    quote.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180", "taxable" => "0" } ])
    quote.save!
    quote
  end

  def frozen_message = "Test Business One has more people than its Free plan includes (3 of 2), so new quotes and new visits wait. Deactivate someone on the Team page, or upgrade on Settings → Plan."

  test "every page says new work is on hold and how to fix it" do
    get admin_root_path
    assert_select "#team-limit-banner", /New quotes and visits are on hold/
    assert_select "#team-limit-banner a[href=?]", admin_team_path
    assert_select "#team-limit-banner a", text: "See plans"
  end

  test "a new quote can't be sent; its draft keeps saving" do
    get new_admin_quote_send_path(@draft)
    assert_select "#team-over-notice", frozen_message
    assert_select "form[action=?]", admin_quote_send_path(@draft), count: 0

    assert_no_difference -> { as_business(@business) { UsageEvent.count } } do
      post admin_quote_send_path(@draft), params: { channel: "link" }
    end
    assert_equal frozen_message, flash[:alert]
    assert as_business(@business) { @draft.reload.draft? }
  end

  test "a new visit can't be booked, but the one in progress is finished, the job completed and invoiced" do
    get new_admin_job_visit_path(@job)
    assert_redirected_to admin_job_path(@job)
    assert_equal frozen_message, flash[:alert]
    assert_no_difference -> { as_business(@business) { Visit.count } } do
      post admin_job_visits_path(@job), params: { visit: { scheduled_on: "2026-11-30", timing: "anytime", duration_minutes: 60 } }
    end
    get admin_job_path(@job)
    assert_select "#visits-held", frozen_message

    # Putting a cancelled visit back on the calendar is a booking too.
    cancelled = as_business(@business) { @job.visits.create!(scheduled_on: Date.new(2026, 12, 2), status: "cancelled", cancelled_at: Time.current) }
    patch restore_admin_job_visit_path(@job, cancelled)
    assert_equal frozen_message, flash[:alert]
    assert_equal "cancelled", as_business(@business) { cancelled.reload.status }

    patch complete_admin_job_visit_path(@job, @visit)
    assert_equal "completed", as_business(@business) { @visit.reload.status }
    patch complete_admin_job_path(@job)
    assert_equal "completed", as_business(@business) { @job.reload.status }
    assert_difference -> { as_business(@business) { Invoice.count } }, 1 do
      post admin_job_invoices_path(@job)
    end
  end

  test "a quote sent before the freeze is still approved and its job made; booking it waits, saying why" do
    @business.update!(auto_create_jobs: true)
    post admin_quote_approval_path(@sent), params: { quote_response: { signer_name: "Maria Lopez", message: "Phone" } }
    job = as_business(@business) { @sent.reload.jobs.sole }
    assert_equal "approved", as_business(@business) { @sent.status }
    get admin_job_path(job)
    assert_select "#visits-held", frozen_message
  end

  test "deactivating someone clears it straight away; reactivating while over is refused" do
    member = @business.business_users.find_by!(user: @extra)
    patch deactivate_admin_member_path(member)
    get admin_root_path
    assert_select "#team-limit-banner", false
    post admin_quote_send_path(@draft), params: { channel: "link" }
    assert as_business(@business) { @draft.reload.sent? }

    patch reactivate_admin_member_path(member) # 2 of 2: no free place
    assert_match "Your Free plan includes 2 people", flash[:alert]
    assert_not member.reload.active?
  end

  test "upgrading clears it straight away" do
    @business.update!(plan_overrides: { "limits" => { "team_members" => 5 } })
    get new_admin_job_visit_path(@job)
    assert_response :success
  end

  test "accepting an invitation is refused with a clear message while there's no free place" do
    @business.update!(plan_overrides: { "limits" => { "team_members" => nil } })
    invitation = as_business(@business) { Invitation.create!(email: "late@example.com", role: "technician", invited_by: @owner) }
    @business.update!(plan_overrides: {})
    late = User.create!(email: "late@example.com", password: "password123", first_name: "Late", confirmed_at: Time.current)
    sign_in late
    post accept_invitation_path(invitation.token)
    assert_response :conflict
    assert_select "#invitation-unavailable", "Test Business One has no free seats on its plan. Ask the owner."
    assert_not @business.business_users.exists?(user: late)
  end

  test "before a smaller plan, Settings → Plan says who it would deactivate, and that the owner can choose first" do
    @business.update!(plan_overrides: {}, comp_plan: plans(:business))
    @business.with_lock { Billing::PlanResolver.apply!(@business) }
    get admin_plan_path
    assert_select "#team-downgrade-starter", false # 3 of 3: it fits
    assert_select "#team-downgrade-free", "Free includes 2 people, 1 person fewer than you have now. If you move to it, Technician would be deactivated, as the most recently joined; their open visits would be left unassigned. To choose who stays, deactivate others on the Team page first."
  end
end
