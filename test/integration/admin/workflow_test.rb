require "test_helper"

# #621: how the business works. Requests and Quotes can each be switched off, at setup or in
# Settings → Workflow → How you work; Jobs and Invoices are always on. A stage switched off is
# hidden (sidebar, Home, checklist, tour, new-item buttons), its data kept and old links working;
# with Requests off the public form is off; automations starting on it pause, saying why.
class Admin::WorkflowTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    @maria = as_business(@business) { Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ]) }
  end

  def workflow(requests:, quotes:, **params) = patch(admin_workflow_path, params: { business: { requests_enabled: requests ? "1" : "0", quotes_enabled: quotes ? "1" : "0" }, **params })

  # QTE-11 (owner, 2026-12-19): the choices Mark approved offers, under How you work.
  test "Recording an approval: a new business's three choices, renamed, reordered, removed and added in one save" do
    get edit_admin_workflow_path
    assert_select "#approval-choices h2", "Recording an approval"
    assert_equal [ "By phone", "In person", "By email" ], css_select("#approval-choices ol input[name='business[approval_choices][]']").map { _1["value"] }
    assert_select "#approval-choices template input[name='business[approval_choices][]']"

    patch admin_approval_choices_path, params: { business: { approval_choices: [ "In person", " By phone call ", "", "by PHONE CALL", "On site" ] } }
    assert_redirected_to edit_admin_workflow_path(anchor: "approval-choices")
    assert_equal [ "In person", "By phone call", "On site" ], @business.reload.approval_choices

    patch admin_approval_choices_path, params: {}
    assert_equal [], @business.reload.approval_choices, "all removed: Mark approved just asks for a note"

    patch admin_approval_choices_path, params: { business: { approval_choices: Array.new(9) { "Choice #{_1}" } } }
    assert_response :unprocessable_content
    assert_select "#approval-choices-error", /at most 8/
    assert_equal [], @business.reload.approval_choices

    as_business(@business) { @business.update!(quotes_enabled: false) }
    get edit_admin_workflow_path
    assert_select "#approval-choices", 0, "with Quotes off there's nothing to approve"
  end

  test "only those who change settings edit the choices" do
    assert_permission_matrix(owner: true, admin: true, technician: false) { patch admin_approval_choices_path, params: { business: { approval_choices: [ "By phone" ] } } }
  end

  test "setup asks how they work after naming the business; skipping keeps everything on" do
    post admin_business_path, params: { business: { name: "Fresh Start Lawns", industry: "landscaping" } }
    assert_redirected_to edit_admin_workflow_path(from: "setup")
    follow_redirect!
    assert_select "h1", "How do you work?"
    assert_select "#stage-requests input[type=checkbox][name='business[requests_enabled]'][checked]"
    assert_select "#stage-quotes input[type=checkbox][name='business[quotes_enabled]'][checked]"
    assert_select "#stage-jobs", /Always on/
    assert_select "#stage-invoices", /Always on/
    assert_select "a#skip-workflow[href=?]", admin_root_path, "Skip for now"
    fresh = Business.find_by!(name: "Fresh Start Lawns")
    assert [ fresh.requests_on?, fresh.quotes_on? ].all?, "the defaults: both on"

    patch admin_workflow_path(from: "setup"), params: { business: { requests_enabled: "0", quotes_enabled: "0" } }
    assert_redirected_to admin_root_path
    assert_equal [ false, false ], [ fresh.reload.requests_on?, fresh.quotes_on? ]
  end

  test "each combination shows and hides the right things; data is kept and old links still work" do
    quote = as_business(@business) { Quote.start(client: @maria) }
    request = as_business(@business) { ServiceRequest.create!(client: @maria, source: "phone", description: "Ants") }
    [ [ true, true ], [ false, true ], [ true, false ], [ false, false ] ].each do |requests, quotes|
      @business.update!(requests_enabled: requests, quotes_enabled: quotes)
      get admin_root_path
      label = "requests #{requests}, quotes #{quotes}"
      assert_select "#app-sidebar a[href=?]", admin_service_requests_path, (requests ? 1 : 0), label
      assert_select "#app-sidebar a[href=?]", admin_quotes_path, (quotes ? 1 : 0), label
      assert_select "#app-sidebar a[href=?]", admin_jobs_path, 1, "jobs are always on"
      assert_select "#app-sidebar a[href=?]", admin_invoices_path, 1, "invoices are always on"
      assert_select "#setup-requests", (requests ? 1 : 0), label
      assert_select "#setup-quote", (quotes ? 1 : 0), label
      assert_select "#setup-job", (quotes ? 0 : 1), label
      assert_select "#month-summary dt", { text: "Approval rate", count: quotes ? 1 : 0 }, label
      tour = GuidedTour.for(as_business(@business) { @business.business_users.find_by!(user: @owner) }, checklist: nil).keys
      assert_equal requests, tour.include?("requests"), label
      assert_equal quotes, tour.include?("quotes"), label
      get admin_client_path(@maria)
      assert_select "form[action=?] button", admin_quotes_path, (quotes ? 1 : 0), label
      assert_select "a#client-new-job[href=?]", new_admin_job_path(client: @maria.uid), (quotes ? 0 : 1), label

      get edit_admin_quote_path(quote)
      assert_response :success, "an old quote link still works (#{label})"
      get admin_service_request_path(request)
      assert_response :success, "an old request link still works (#{label})"
    end
    assert as_business(@business) { Quote.exists?(quote.id) && ServiceRequest.exists?(request.id) }, "nothing is deleted"
  end

  test "with Quotes off, Home's empty state offers a new job, and the checklist goes job → schedule → invoice → payment" do
    @business.update!(quotes_enabled: false, onboarded_at: nil)
    get admin_root_path
    assert_equal %w[setup-services setup-client setup-job setup-schedule setup-invoice setup-payment],
                 css_select("#setup-checklist li[id^=setup-]").map { _1["id"] }.first(6)
    assert_select "#setup-job a[href=?]", new_admin_job_path, "Create a job"
    job = as_business(@business) { Job.create!(client: @maria, title: "Mowing") }
    get admin_root_path
    assert_select "#setup-job", /Done/
    assert_select "#setup-schedule a[href=?]", new_admin_job_visit_path(job, from: "setup"), "Schedule it" # #618: comes back Home

    @business.update!(onboarded_at: Time.current)
    as_business(@business) { Job.delete_all }
    get admin_root_path
    assert_select "a#new-job[href=?]", new_admin_job_path, "New job"
  end

  test "with Quotes off a request becomes a job: the office's Create job carries the client, services and photos" do
    @business.update!(quotes_enabled: false)
    mowing = as_business(@business) { CatalogItem.create!(name: "Weekly mowing", unit_price: "45", unit: "visit") }
    request = as_business(@business) do
      ServiceRequest.create!(client: @maria, source: "phone", description: "Front and back lawn",
                             services: [ { "catalog_item_id" => mowing.id, "name" => "Weekly mowing" } ]).tap do |r|
        r.photos.attach(io: file_fixture("face.jpg").open, filename: "lawn.jpg", content_type: "image/jpeg")
      end
    end
    get admin_service_request_path(request)
    assert_select "form[action=?] button", quote_admin_service_request_path(request), 0
    assert_select "form#create-job[action=?], form[action=?] button#create-job", job_admin_service_request_path(request), job_admin_service_request_path(request)
    post job_admin_service_request_path(request)
    job = as_business(@business) { Job.find_by!(service_request: request) }
    assert_redirected_to admin_job_path(job)
    as_business(@business) do
      assert_equal [ @maria, "Weekly mowing", "Front and back lawn" ], [ job.client, job.title, job.internal_notes ]
      assert_equal [ [ "Weekly mowing", 4500 ] ], job.line_items.map { [ _1.name, _1.unit_price_cents ] }
      assert_equal 1, job.attachments.count, "the request's photos"
      assert_equal "job_created", request.reload.status
    end
    post job_admin_service_request_path(request)
    assert_equal 1, as_business(@business) { Job.where(service_request: request).count }, "a second press opens the same job"
    get admin_service_request_path(request)
    assert_select "a#request-job[href=?]", admin_job_path(job)
    assert_select ".badge", /Job made/
    assert_not_found_across_businesses { post job_admin_service_request_path(in_other_business(businesses(:two)) { ServiceRequest.create!(client: Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100999" } ]), source: "phone", description: "x") }) }
  end

  test "with Quotes off a technician's follow-up ends in Create job, and the office schedules it" do
    @business.update!(quotes_enabled: false)
    tech = member_with_role(:technician)
    request = as_business(@business) do
      ServiceRequest.create!(client: @maria, source: "phone", description: "Ants in the kitchen").tap do |r|
        RequestFollowUp.assign!(r, { user: tech, scheduled_on: @business.today }, by: @owner).done!(by: tech)
      end
    end
    sign_out :user
    sign_in tech
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_my_request_path(request)
    assert_select "#create-job", /Create job/
    assert_select "form[action=?]", quote_admin_my_request_path(request), 0
    post job_admin_my_request_path(request)
    assert_redirected_to admin_my_day_path
    assert_match(/Job J-\d+ is made from the request. The office will schedule it./, flash[:notice])
    assert_equal "job_created", as_business(@business) { request.reload.status }
  end

  test "Home keeps answers to quotes sent before Quotes went off" do
    quote = as_business(@business) do
      Quote.start(client: @maria).tap do |q|
        q.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ]) && q.save!
        q.mark_sent!(by: @owner, channel: "link")
        q.update_columns(status: "changes_requested")
      end
    end
    @business.update!(quotes_enabled: false)
    get admin_root_path
    assert_select "#group-changes_requested", /#{quote.client.display_name}/
    as_business(@business) { quote.update_columns(status: "declined") }
    get admin_root_path
    assert_select "#group-changes_requested", 0, "gone once there's nothing in it"
  end

  test "with Requests off the public request form is off and leaves the sitemap; switching back restores it" do
    @business.update!(request_form_enabled: true, request_form_indexable: true, requests_enabled: false)
    sign_out :user
    get public_request_path(@business.handle)
    assert_response :success
    assert_select "form[action=?]", public_request_path(@business.handle), 0
    assert_no_difference -> { as_business(@business) { ServiceRequest.count } } do
      post public_request_path(@business.handle), params: { request_submission: { name: "Ann", email: "ann@example.com", description: "Help" } }
    end
    get sitemap_path(format: :xml)
    assert_no_match public_request_path(@business.handle), response.body
    @business.update!(requests_enabled: true)
    get public_request_path(@business.handle)
    assert_select "form"
  end

  test "at setup, the quotes warning has its own way on, so Continue doesn't loop" do
    as_business(@business) { Quote.start(client: @maria) }
    patch admin_workflow_path(from: "setup"), params: { business: { requests_enabled: "1", quotes_enabled: "0" } }
    assert_response :unprocessable_content
    assert_select "#quotes-off-warning"
    assert_select "input[type=hidden][name=confirmed][value='1']"
    assert_select "#workflow-form [type=submit][value=?]", "Turn Quotes off anyway"
    patch admin_workflow_path(from: "setup"), params: { confirmed: "1", business: { requests_enabled: "1", quotes_enabled: "0" } }
    assert_redirected_to admin_root_path
  end

  test "turning Quotes off with quotes waiting warns with the counts, and doesn't block" do
    as_business(@business) do
      Quote.start(client: @maria)
      sent = Quote.start(client: @maria)
      sent.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ]) && sent.save!
      sent.mark_sent!(by: @owner, channel: "link")
    end
    get edit_admin_workflow_path
    assert_select "#settings-nav", /Workflow/
    workflow(requests: true, quotes: false)
    assert_response :unprocessable_content
    assert_select "#quotes-off-warning", /You have 1 draft quote and 1 sent quote waiting/
    assert @business.reload.quotes_on?, "not yet"
    workflow(requests: true, quotes: false, confirmed: "1")
    assert_redirected_to edit_admin_workflow_path
    assert_match "You work with Requests, Jobs, and Invoices.", flash[:notice]
    assert_not @business.reload.quotes_on?
    workflow(requests: true, quotes: true)
    assert @business.reload.quotes_on?, "on again with no warning"
  end

  test "automations that start on a switched-off stage pause, and the page says why" do
    @business.update!(plan: plans(:pro))
    rule = as_business(@business) { AutomationRule.create!(name: "Thank on approval", trigger: "quote_approved", delay_minutes: 0, conditions: {}, actions: [ { "type" => "notify_team", "team" => "office" } ]) }
    other = as_business(@business) { AutomationRule.create!(name: "On booking", trigger: "visit_scheduled", delay_minutes: 0, conditions: {}, actions: [ { "type" => "notify_team", "team" => "office" } ]) }
    @business.update!(quotes_enabled: false)
    get admin_automations_path
    assert_select "#settings-nav [aria-current]", /Workflow/
    assert_select "#automation-#{rule.uid}-paused", /Paused: Quotes are switched off in How you work/
    assert_select "#automation-#{other.uid}-paused", 0
    quote = as_business(@business) { Quote.start(client: @maria) }
    assert_no_difference -> { as_business(@business) { AutomationRun.count } } do
      Automation.trigger("quote_approved", quote)
    end
    assert_nil as_business(@business) { rule.reload }.paused_reason(@business.reload.tap { _1.update!(quotes_enabled: true) })
  end

  test "Settings → Workflow is for Owners and Admins; Automations moved there at the same address" do
    get admin_automations_path
    assert_select "#settings-nav a[aria-current]", "Workflow"
    assert_permission_matrix(owner: true, admin: true, technician: false) { get edit_admin_workflow_path }
  end

  test "another business's workflow is its own" do
    @business.update!(quotes_enabled: false)
    other = businesses(:two)
    assert other.reload.quotes_on?
    sign_out :user
    sign_in users(:two)
    post switch_admin_business_path, params: { business: other.uid }
    get admin_root_path
    assert_select "#app-sidebar a[href=?]", admin_quotes_path, 1
  end
end
