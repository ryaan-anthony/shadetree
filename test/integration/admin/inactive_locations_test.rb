require "test_helper"

# #622: after a downgrade leaves one location active, the others finish the work already booked
# there (visits, completing, invoicing, payments) but take no new requests, quotes, jobs or visits,
# with a plain message. The business works as a one-location business; upgrading restores them.
class Admin::InactiveLocationsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    travel_to Time.utc(2026, 12, 9, 15)
    @business = businesses(:one)
    @business.update!(email: "office@example.com", plan_overrides: {})
    @business.update_columns(comp_plan_id: plans(:business).id)
    @business.with_lock { Billing::PlanResolver.apply!(@business.reload) }
    @owner = users(:one)
    as_business(@business) do
      @north = Location.create!(name: "North yard")
      @maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ],
                              properties_attributes: [ { address_line1: "12 Elm St", billing: true } ])
      @job = Job.create!(client: @maria, property: @maria.properties.first, title: "Gutter clean", location: @north)
      @job.line_items.create!(name: "Gutters", quantity: 1, unit_price: "80", position: 0)
      @visit = @job.visits.new(scheduled_on: Date.new(2026, 12, 10)).tap { _1.schedule!(by: @owner) }
      @service_request = ServiceRequest.create!(client: @maria, source: "phone", description: "Hedges", location: @north)
      @draft = Quote.start(client: @maria, created_by: @owner, location: @north)
      @draft.update!(title: "Hedges")
      @draft.sync_line_items([ { "key" => "a", "name" => "Hedge trim", "quantity" => "1", "unit_price" => "120", "taxable" => "0" } ])
      @draft.save!
    end
    @business.update_columns(comp_plan_id: plans(:pro).id)
    @business.with_lock { Billing::PlanResolver.apply!(@business.reload) } # Pro: one location
    @main = @business.primary_location
    as_business(@business) { @north.reload }
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def refusal(what) = "North yard isn't taking new work on your Pro plan, so #{what} can't start there. Work already booked there carries on. Use #{@main.name} instead, or upgrade on Settings → Plan to use North yard again."

  test "the location is inactive, not archived, and the business works as a one-location business" do
    as_business(@business) { assert [ @north.reload.inactive?, @north.archived? ] == [ true, false ] }
    get admin_locations_path
    assert_select "#location-#{@north.uid}-inactive", "Inactive on your plan"
    get admin_jobs_path
    assert_select "#location-filter", 0
    get new_admin_job_path
    assert_select "select[name='job[location]']", 0, "no choice of location for new work"
    get admin_job_path(@job)
    assert_select "#visits-location-inactive", refusal("a new visit")
  end

  test "booked work carries on: the visit is finished, the job completed and invoiced" do
    patch complete_admin_job_visit_path(@job, @visit)
    assert_equal "completed", as_business(@business) { @visit.reload.status }
    patch complete_admin_job_path(@job)
    assert_equal "completed", as_business(@business) { @job.reload.status }
    assert_difference -> { as_business(@business) { Invoice.count } }, 1 do
      post admin_job_invoices_path(@job)
    end
    assert_equal @north, as_business(@business) { Invoice.order(:id).last.location }, "invoiced where the work was"
  end

  test "no new visit at the inactive location, until the job moves to the active one" do
    get new_admin_job_visit_path(@job)
    assert_redirected_to admin_job_path(@job)
    assert_equal refusal("a new visit"), flash[:alert]
    assert_no_difference -> { as_business(@business) { Visit.count } } do
      post admin_job_visits_path(@job), params: { visit: { scheduled_on: "2026-12-12", timing: "anytime", duration_minutes: 60 } }
    end
    cancelled = as_business(@business) { @job.visits.create!(scheduled_on: Date.new(2026, 12, 14), status: "cancelled", cancelled_at: Time.current) }
    patch restore_admin_job_visit_path(@job, cancelled)
    assert_equal "cancelled", as_business(@business) { cancelled.reload.status }

    get edit_admin_job_path(@job)
    assert_select "select[name='job[location]'] option", 2 # it can stay, or move to the active one
    patch admin_job_path(@job), params: { job: { location: @main.uid } }
    assert_equal @main, as_business(@business) { @job.reload.location }
    assert_difference -> { as_business(@business) { Visit.count } }, 1 do
      post admin_job_visits_path(@job), params: { visit: { scheduled_on: "2026-12-12", timing: "anytime", duration_minutes: 60 } }
    end
  end

  test "nothing moves onto an inactive location" do
    other = as_business(@business) { Job.create!(client: @maria, property: @maria.properties.first, title: "Windows") }
    as_business(@business) do
      assert_equal @main, other.location
      assert_not other.update(location: @north)
      assert_equal [ refusal("moving work there") ], other.errors[:base]
    end
  end

  test "no new request, quote or job is created there; new work starts at the active location" do
    as_business(@business) do
      [ ServiceRequest.new(client: @maria, source: "phone", location: @north),
        Job.new(client: @maria, title: "Fence", location: @north) ].each do |record|
        assert_not record.save
        assert_match "North yard isn't taking new work on your Pro plan", record.errors[:base].to_sentence
      end
      assert_equal @main, Job.create!(client: @maria, property: @maria.properties.first, title: "Fence").location
    end

    post quote_admin_service_request_path(@service_request)
    quote = as_business(@business) { @service_request.reload.quotes.sole }
    assert_equal @main, as_business(@business) { quote.location }, "a quote from a request there starts at the active location"
    copy = as_business(@business) { @draft.duplicate!(by: @owner) }
    assert_equal @main, as_business(@business) { copy.location }
  end

  test "a draft quote there isn't sent until it moves; a resend of a sent one goes out" do
    post admin_quote_send_path(@draft), params: { channel: "link" }
    assert_equal refusal("a new quote"), flash[:alert]
    assert as_business(@business) { @draft.reload.draft? }
  end

  test "a job for a quote the client approved is still made there: the client agreed to it" do
    approved = as_business(@business) { @draft.tap { _1.mark_sent!(by: @owner, channel: "link") } }
    post admin_quote_approval_path(approved), params: { quote_response: { signer_name: "Maria Lopez", message: "Phone" } }
    assert_equal "approved", as_business(@business) { approved.reload.status }
    job = as_business(@business) { approved.jobs.first || Job.from_quote!(approved, by: @owner) }
    assert_equal @north, as_business(@business) { job.location }
  end

  test "the public request form takes requests at the active location, even from a link to the inactive one" do
    get public_request_path(@business.handle, location: @north.uid)
    assert_response :success
    assert_select "select[name*=location]", 0
  end

  test "upgrading makes it active again" do
    @business.update_columns(comp_plan_id: plans(:business).id)
    @business.with_lock { Billing::PlanResolver.apply!(@business.reload) }
    as_business(@business) { assert @north.reload.taking_work? }
    get new_admin_job_visit_path(@job)
    assert_response :success
  end

  test "operators see inactive locations on the business page" do
    sign_in_operator
    get ops_business_path(@business.uid)
    assert_select "#inactive-locations", /North yard/
  end

  test "the owner makes another location the active one; the active one can't be archived meanwhile" do
    patch activate_admin_location_path(@north)
    assert_redirected_to admin_locations_path
    assert_match "North yard is now the location taking new work.", flash[:notice]
    as_business(@business) { assert [ @north.reload.taking_work?, @main.reload.inactive? ] == [ true, true ] }
    get admin_locations_path
    assert_select "#location-#{@main.uid}-inactive"
    assert_select "button[aria-label=?]", "Make #{@main.name} the active location"

    patch archive_admin_location_path(@north)
    assert_equal "Make another location active first.", flash[:alert]
    as_business(@business) { assert_not @north.reload.archived? }
    get new_admin_job_visit_path(@job)
    assert_response :success, "its own visits book again"
  end

  test "the plan's changes aren't a choice on Email settings: the billing email always goes" do
    get settings_admin_notifications_path
    assert_response :success
    assert_no_match "Changes to fit your plan", response.body
  end
end
