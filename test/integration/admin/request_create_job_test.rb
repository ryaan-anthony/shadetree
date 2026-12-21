require "test_helper"

# F2 (#655): with Quotes on, the office can make a job straight from a request (ACC-11's
# Quotes-off path); with Quotes off, no quote wording is left; the owner's checklist is the
# owner's; a client added while logging the request is a new client.
class Admin::RequestCreateJobTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    @maria = as_business(@business) { Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ]) }
    travel 2.days # Maria isn't a client added just now
    @furnace = as_business(@business) { CatalogItem.create!(name: "Furnace repair", unit_price: "189", unit: "visit") }
  end

  def log_request(**attrs)
    as_business(@business) do
      ServiceRequest.create!(client: @maria, source: "phone", description: "No heat, two kids at home",
                             services: [ { "catalog_item_id" => @furnace.id, "name" => "Furnace repair" } ], **attrs).tap do |r|
        r.photos.attach(io: file_fixture("face.jpg").open, filename: "furnace.jpg", content_type: "image/jpeg")
      end
    end
  end

  test "with Quotes on, the office has Create job next to Create quote, and it fills the job as with Quotes off" do
    assert @business.quotes_on?
    request = log_request
    get admin_service_request_path(request)
    assert_select "form[action=?] button", quote_admin_service_request_path(request), 1
    assert_select "form[action=?] button#create-job", job_admin_service_request_path(request), 1
    assert_select "#request-next-step", /Create quote and Create job both fill in the client, the address and these services and attach the photos/
    assert_select "#request-quotes", 1

    post job_admin_service_request_path(request)
    job = as_business(@business) { Job.find_by!(service_request: request) }
    assert_redirected_to admin_job_path(job)
    as_business(@business) do
      assert_equal [ @maria, "Furnace repair", "No heat, two kids at home" ], [ job.client, job.title, job.internal_notes ]
      assert_equal [ [ "Furnace repair", 18_900 ] ], job.line_items.map { [ _1.name, _1.unit_price_cents ] }
      assert_equal 1, job.attachments.count
      assert_equal "job_created", request.reload.status
    end
    get admin_service_request_path(request)
    assert_select "a#request-job[href=?]", admin_job_path(job)
    assert_select "#create-job", 0
    assert_not_found_across_businesses { post job_admin_service_request_path(in_other_business(businesses(:two)) { ServiceRequest.create!(client: Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100999" } ]), source: "phone", description: "x") }) }
  end

  test "with Quotes on, a quoted request offers no Create job, and the server refuses one" do
    request = log_request
    post quote_admin_service_request_path(request)
    get admin_service_request_path(request)
    assert_select "#create-job", 0
    post job_admin_service_request_path(request)
    assert_redirected_to admin_service_request_path(request)
    assert_match(/has a quote/, flash[:alert])
    assert_not as_business(@business) { Job.exists?(service_request: request) }
  end

  test "with Quotes on, a technician can't make a job from their request, even by posting" do
    tech = member_with_role(:technician)
    request = log_request
    as_business(@business) { RequestFollowUp.assign!(request, { user: tech, scheduled_on: @business.today }, by: @owner).done!(by: tech) }
    sign_out :user
    sign_in tech
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_my_request_path(request)
    assert_select "#create-job", 0
    post job_admin_my_request_path(request)
    assert_response :forbidden
    post job_admin_service_request_path(request)
    assert_response :forbidden
    assert_not as_business(@business) { Job.exists?(service_request: request) }
  end

  test "with Quotes off, the request page, services, new job and tour have no quote wording" do
    @business.update!(quotes_enabled: false)
    request = log_request
    get admin_service_request_path(request)
    assert_select "#request-next-step", /Create job fills in the client, the address and these services and attaches the photos\. You schedule it next\./
    assert_select "#request-quotes", 0
    as_business(@business) { CatalogItem.create!(name: "Parts and materials", unit: "each") }
    get admin_catalog_items_path
    assert_select "span", "Priced on the job"
    assert_no_match(/Price on quote/, response.body)
    get admin_catalog_prices_path
    assert_select "header, .page-header, main", /stays "Priced on the job": you price it on each job/
    get new_admin_job_path
    assert_no_match(/approved quotes/, response.body)
    assert_select "[data-catalog-picker-unpriced-value=?]", "Priced on the job"

    membership = as_business(@business) { @business.business_users.find_by!(user: @owner) }
    texts = GuidedTour.for(membership, checklist: nil).stops.map(&:text).join(" ")
    assert_no_match(/quote/i, texts)
    assert_equal "Requests from your online form and calls you log land here. Open one to turn it into a job in one click.",
                 FirstTimeTips.text("requests", business: @business)
  end

  test "a request whose quote came before Quotes went off still lists it" do
    request = log_request
    post quote_admin_service_request_path(request)
    @business.update!(quotes_enabled: false)
    get admin_service_request_path(request)
    assert_select "#request-quotes", 1
  end

  test "a completed job without an invoice doesn't say once it's completed" do
    job = as_business(@business) { Job.create!(client: @maria, title: "Mowing") }
    as_business(@business) { job.update_columns(status: "completed") }
    get admin_job_path(job)
    assert_no_match(/Once it's completed/, response.body)
    assert_match(/Not invoiced yet\. Create invoice, in the banner above, bills what was done\./, response.body)
  end

  test "the setup checklist is the Owner's: an Admin doesn't see it on Home or in the tour" do
    @business.update!(onboarded_at: nil)
    get admin_root_path
    assert_select "#setup-checklist", 1
    admin = member_with_role(:admin)
    sign_out :user
    sign_in admin
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_root_path
    assert_select "#setup-checklist", 0
    membership = as_business(@business) { @business.business_users.find_by!(user: admin) }
    checklist = SetupChecklist.new(@business, membership:)
    assert_not_includes GuidedTour.for(membership, checklist:).stops.flat_map(&:targets), "checklist"
  end

  test "a client added while logging the request is a new client; one from before is existing" do
    request = log_request
    get admin_service_request_path(request)
    assert_select "header, .page-header, main", /Existing client/

    lou = as_business(@business) { Client.create!(display_name: "Lou Park", contact_methods_attributes: [ { kind: "phone", value: "5550100123" } ]) }
    first = as_business(@business) { ServiceRequest.create!(client: lou, source: "phone", description: "Mowing") }
    get admin_service_request_path(first)
    assert_match(/New client/, response.body)
    travel 1.hour
    second = as_business(@business) { ServiceRequest.create!(client: lou, source: "phone", description: "Edging too") }
    get admin_service_request_path(second)
    assert_match(/Existing client/, response.body)
  end
end
