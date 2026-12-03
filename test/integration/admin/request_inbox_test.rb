require "test_helper"

# CLI-04: the request inbox, logging a request, notes, statuses and quotes from requests.
class Admin::RequestInboxTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    as_business(@business) do
      @mowing = CatalogItem.create!(name: "Weekly mowing", unit: "visit", unit_price: "45", show_on_request_form: true, description: "Mow and trim")
      @maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ],
                              properties_attributes: [ { address_line1: "12 Elm St", billing: true } ])
      @service_request = ServiceRequest.create!(client: @maria, source: "form", description: "Front and back", timing: "As soon as possible",
                                        services: [ { "catalog_item_id" => @mowing.id, "name" => "Weekly mowing" } ],
                                        contact_name: "Maria Lopez", contact_phone: "5550100100", matched_existing_client: true,
                                        address: { "address_line1" => "9 Oak Ave", "city" => "Austin" })
      @service_request.photos.attach(io: file_fixture("logo.png").open, filename: "yard.png", content_type: "image/png")
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  test "only Owners and Admins see requests, and another business's aren't found" do
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { get admin_service_requests_path }
    assert_permission_matrix(owner: true, admin: true, technician: false) { post quote_admin_service_request_path(@service_request) }
    sign_in users(:two)
    post switch_admin_business_path, params: { business: businesses(:two).uid }
    assert_not_found_across_businesses { get admin_service_request_path(@service_request) }
    assert_not_found_across_businesses { patch status_admin_service_request_path(@service_request, status: "archived") }
    assert_not_found_across_businesses { post admin_service_request_notes_path(@service_request), params: { service_request_note: { body: "x" } } }
  end

  test "#511: a form request that matched a client under another name shows the name typed in the list, the timeline and the request" do
    get admin_service_requests_path
    assert_select "#request-#{@service_request.uid} [data-typed-name]", false, "the client's own request under their own name looks as before"

    as_business(@business) { @service_request.update!(contact_name: "Jane Stranger") }
    get admin_service_requests_path
    assert_select "#request-#{@service_request.uid}", /Maria Lopez.*Typed as “Jane Stranger”/m
    get admin_client_path(@maria)
    assert_select "#client-timeline", /Request for Weekly mowing received \(typed as “Jane Stranger”\)/
    get admin_service_request_path(@service_request)
    assert_select "dl", /Name typed\s*Jane Stranger/

    # Only a different name counts: case and spacing aside, it's the same person.
    as_business(@business) { @service_request.update!(contact_name: "maria  LOPEZ") }
    get admin_service_requests_path
    assert_select "#request-#{@service_request.uid} [data-typed-name]", false
  end

  test "the inbox lists new requests with a count in the navigation" do
    get admin_service_requests_path
    assert_select ".side-link", /Requests\s*1/
    assert_select "nav.tabs a[aria-current=page]", /New\s*1/
    assert_select "#request-#{@service_request.uid}", /Maria Lopez.*Weekly mowing.*Front and back.*Request form.*1 photo.*9 Oak Ave/m
    assert_select "#request-#{@service_request.uid} .sr-only", /Not opened by you/
    assert_select "#request-#{@service_request.uid}", /Maria Lopez\s*, As soon as possible/ # #497: heard as two things
  end

  test "only an as-soon-as-possible request is badged, in the list and on the request (#497)" do
    get admin_service_request_path(@service_request)
    assert_select ".card .badge-warning", "As soon as possible"
    { "ASAP" => true, "ASAP!" => true, "a.s.a.p." => true, "as soon as possible!!" => true,
      "asap - today" => false, "urgent" => false }.each do |timing, asap|
      assert_equal asap, as_business(@business) { ServiceRequest.new(timing:).asap? }, "#{timing.inspect}: staff may type it short"
    end
    [ "In the next few weeks", "I'm flexible", nil ].each do |timing|
      as_business(@business) { @service_request.update!(timing:) }
      get admin_service_requests_path
      assert_select "#request-#{@service_request.uid} .badge", false
      get admin_service_request_path(@service_request)
      assert_select ".badge-warning", { text: "As soon as possible", count: 0 }
    end
  end

  test "the header mentions the request form only while it's on (#498)" do
    @business.update!(request_form_enabled: false)
    get admin_service_requests_path
    assert_select ".page-lede", "New work from phone calls, emails and visits you log."
    assert_select "button", { text: /Copy form link/, count: 0 }
    as_business(@business) { ServiceRequest.delete_all }
    get admin_service_requests_path
    assert_select "form[action=?] button", admin_business_path, "Turn it on"
    patch admin_business_path, params: { tab: "request_form", from: "requests", business: { request_form_enabled: "1" } }
    assert_redirected_to admin_service_requests_path
    assert_equal "Your request form is on.", flash[:notice]
    @business.update!(request_form_enabled: false)
    # Office staff who can't change settings don't get the button.
    @business.update!(plan_overrides: { "features" => { "custom_roles" => true }, "limits" => { "team_members" => nil } })
    role = as_business(@business) { Role.create!(name: "Office", permissions: %w[office]) }
    clerk = User.create!(email: "clerk@example.com", password: "password123", first_name: "Cleo", confirmed_at: Time.current)
    BusinessUser.create!(user: clerk, business: @business, role: "custom", role_id: role.id)
    sign_in clerk
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_service_requests_path
    assert_select "button", { text: "Turn it on", count: 0 }
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
    @business.update!(request_form_enabled: true)
    get admin_service_requests_path
    assert_select ".page-lede", "New work from your request form and phone calls."
    assert_select "button", /Copy form link/
  end

  test "opening a request shows everything and records who saw it" do
    get admin_service_request_path(@service_request)
    assert_response :success
    assert_select "dd", "5550100100" # a fictional 555-01xx number is shown as typed (#289)
    assert_select "dd", "9 Oak Ave, Austin"
    assert_select "dd", "Weekly mowing"
    assert_select "img[alt=?]", "Photo 1 from Maria Lopez"
    assert_select "p", /Matched to Maria Lopez/
    assert_select "aside li", /#{users(:one).full_name}/
    assert_equal [ users(:one).id ], as_business(@business) { @service_request.views.pluck(:user_id) }

    get admin_service_requests_path
    assert_select "#request-#{@service_request.uid} .sr-only", { text: /Not opened by you/, count: 0 }
    get admin_service_request_path(@service_request)
    assert_equal 1, as_business(@business) { @service_request.views.count }
  end

  test "statuses change by hand, and creating a quote marks it quoted" do
    patch status_admin_service_request_path(@service_request, status: "in_progress")
    assert_equal "in_progress", as_business(@business) { @service_request.reload.status }
    patch status_admin_service_request_path(@service_request, status: "bogus")
    assert_response :unprocessable_content
    patch status_admin_service_request_path(@service_request, status: "quoted")
    assert_response :unprocessable_content, "Quoted only comes from making a quote"

    post quote_admin_service_request_path(@service_request)
    quote = as_business(@business) { Quote.order(:id).last }
    assert_redirected_to edit_admin_quote_path(quote)
    as_business(@business) do
      assert_equal "quoted", @service_request.reload.status
      assert_equal @service_request, quote.service_request
      assert_equal @maria, quote.client
      assert_equal "12 Elm St", quote.property.address_line1, "a new typed address isn't added to the client"
      assert_equal [ "12 Elm St" ], @maria.properties.map(&:address_line1)
      assert_equal [ [ "Weekly mowing", "Mow and trim", 4_500 ] ], quote.line_items.map { [ _1.name, _1.description, _1.unit_price_cents ] }
      assert_equal 1, quote.attachments.count
      assert_equal "Front and back", quote.internal_notes, "what they wrote is kept for the team (#497)"
    end
    follow_redirect!
    assert_select "textarea[name='quote[internal_notes]']", "Front and back"
    assert_select "a[href=?]", admin_service_request_path(@service_request), /'s request of / # #289: no R- code for owners
    assert_no_match(/R-\w{8}/, response.body)
    assert_select "p", /They asked about.*9 Oak Ave, Austin.*isn't one of/m
    get admin_service_request_path(@service_request)
    assert_select "a", /#{quote.number}/
    # While that draft is unsent, Create quote opens it instead of making a second (owner, 2026-11-22).
    post quote_admin_service_request_path(@service_request)
    assert_redirected_to edit_admin_quote_path(quote)
    assert_equal "This request already has a draft quote, #{quote.number}. Here it is: send it before starting another.", flash[:notice]
    assert_equal 1, as_business(@business) { @service_request.quotes.count }
    # Once it's been sent, another may follow, and every quote made from it is listed.
    as_business(@business) { quote.update_columns(status: "sent", sent_at: Time.current) }
    post quote_admin_service_request_path(@service_request)
    second = as_business(@business) { Quote.order(:id).last }
    assert_not_equal quote, second
    assert_redirected_to edit_admin_quote_path(second)
    assert_equal 2, as_business(@business) { @service_request.quotes.count }
    get admin_service_request_path(@service_request)
    [ quote, second ].each { assert_select "a", /#{_1.number}/ }

    # With every quote deleted, it's back in progress.
    as_business(@business) { @service_request.quotes.each(&:destroy!) }
    assert_equal "in_progress", as_business(@business) { @service_request.reload.status }
  end

  test "a request with no service makes a draft with one blank line and says so (#590)" do
    as_business(@business) { @service_request.update!(services: []) }
    post quote_admin_service_request_path(@service_request)
    quote = as_business(@business) { Quote.order(:id).last }
    assert_redirected_to edit_admin_quote_path(quote)
    assert_match "The request didn't name a service, so it starts with one blank line", flash[:notice]
    assert_equal [ [ true, 1 ] ], as_business(@business) { quote.line_items.map { [ _1.name.blank?, _1.quantity.to_i ] } }
    follow_redirect!
    assert_select "#line-request-0 .error-text", /Give this line a name/
  end

  test "an archived or revising draft doesn't hold the request; an archived request can still be quoted from the inbox" do
    post quote_admin_service_request_path(@service_request)
    first = as_business(@business) { Quote.order(:id).last }
    as_business(@business) { first.update_columns(archived_at: Time.current) }
    post quote_admin_service_request_path(@service_request)
    second = as_business(@business) { Quote.order(:id).last }
    assert_redirected_to edit_admin_quote_path(second)
    assert_not_equal first, second, "an archived draft doesn't count"

    as_business(@business) { second.update_columns(status: "draft", revision: 2, sent_at: 1.day.ago) } # a sent quote being revised
    post quote_admin_service_request_path(@service_request)
    assert_equal 3, as_business(@business) { @service_request.quotes.count }, "it was sent: another may follow"

    as_business(@business) { @service_request.quotes.update_all(status: "sent"); @service_request.update_columns(status: "archived") }
    post quote_admin_service_request_path(@service_request)
    assert_equal 4, as_business(@business) { @service_request.quotes.count }, "as before, the inbox can quote an archived request"
  end

  # Run one after the other here; the request's row lock in create_quote! is what makes two at
  # once wait and see the first's draft.
  test "a second Create quote, checked under the lock, finds the first's draft" do
    first = as_business(@business) { @service_request.create_quote!(by: users(:one), once: true, refuse_archived: false) }
    error = assert_raises(ServiceRequest::AlreadyQuoted) { as_business(@business) { @service_request.create_quote!(by: users(:one), once: true, refuse_archived: false) } }
    assert_equal first, error.quote
  end

  test "a technician's open draft is named as theirs, and holds the request even with its client changed" do
    tech = member_with_role(:technician)
    draft = as_business(@business) { @service_request.create_quote!(by: tech) }
    post quote_admin_service_request_path(@service_request)
    assert_redirected_to edit_admin_quote_path(draft)
    assert_match "already has a draft quote by #{tech.full_name}, #{draft.number}", flash[:notice]
    other = as_business(@business) { Client.create!(display_name: "Ana Diaz", contact_methods_attributes: [ { kind: "phone", value: "5125550177" } ]) }
    as_business(@business) { draft.update_columns(client_id: other.id) }
    post quote_admin_service_request_path(@service_request)
    assert_redirected_to edit_admin_quote_path(draft)
  end

  test "a sent quote's page links back to its request (QTE-06)" do
    post quote_admin_service_request_path(@service_request)
    quote = as_business(@business) { Quote.order(:id).last.tap { _1.update_columns(status: "sent", sent_at: Time.current) } }
    get admin_quote_path(quote)
    assert_response :success
    assert_select "a[href=?]", admin_service_request_path(@service_request), /'s request of /
    assert_select "p", { text: /They asked about/, count: 0 }, "the address note is for drafts, where the property can still change"
  end

  test "the builder stops pointing out the typed address once the client has it" do
    post quote_admin_service_request_path(@service_request)
    quote = as_business(@business) { Quote.order(:id).last }
    get edit_admin_quote_path(quote)
    assert_select "p", /They asked about.*9 Oak Ave/m
    as_business(@business) { @maria.properties.create!(address_line1: "9 oak ave ") }
    get edit_admin_quote_path(quote)
    assert_select "a[href=?]", admin_service_request_path(@service_request)
    assert_select "p", { text: /They asked about/, count: 0 }
  end

  test "an archived client's request can't be quoted until they're restored" do
    as_business(@business) { @maria.archive! }
    post quote_admin_service_request_path(@service_request)
    assert_match "is archived", flash[:alert]
    assert_equal 0, as_business(@business) { Quote.count }
  end

  test "hovering a request (Turbo's prefetch) doesn't count as seeing it" do
    get admin_service_request_path(@service_request), headers: { "X-Sec-Purpose" => "prefetch" }
    assert_empty as_business(@business) { @service_request.views.to_a }
  end

  test "staff log a request from a call, with the client and services" do
    get new_admin_service_request_path
    assert_response :success
    hidden = as_business(@business) { CatalogItem.create!(name: "Snow removal", unit: "visit", show_on_request_form: false) }
    property = as_business(@business) { @maria.properties.sole }
    post admin_service_requests_path, params: { service_request: { client: @maria.uid, property: property.uid, source: "phone",
                                                                   description: "Called about mowing", service_ids: [ @mowing.uid, hidden.uid ] } }
    logged = as_business(@business) { ServiceRequest.order(:id).last }
    assert_redirected_to admin_service_request_path(logged)
    assert_equal [ "phone", "new", users(:one).id, [ "Weekly mowing", "Snow removal" ], @maria.id, property.id ],
                 [ logged.source, logged.status, logged.created_by_id, logged.service_names, logged.client_id, logged.property_id ]
    get new_admin_service_request_path
    assert_select "select[name='service_request[property]']"
    get property_options_admin_quotes_path(client: @maria.uid, name: "service_request[property]")
    assert_select "select[name='service_request[property]'] option", /12 Elm St/

    post admin_service_requests_path, params: { service_request: { client: "", source: "phone", description: "" } }
    assert_response :unprocessable_content
    assert_select ".error-text", /Choose a client, or add a new one\./
    post admin_service_requests_path, params: { service_request: { client: @maria.uid, source: "phone", description: "" } }
    assert_select ".error-text", "Say what they need."
  end

  test "internal notes are added with who wrote them" do
    post admin_service_request_notes_path(@service_request), params: { service_request_note: { body: "Gate code 1234" } }
    get admin_service_request_path(@service_request)
    assert_select "#notes li", /Gate code 1234.*#{users(:one).full_name}/m
    post admin_service_request_notes_path(@service_request), params: { service_request_note: { body: " " } }
    assert_equal "Write something before adding the note.", flash[:alert]
  end

  test "requests appear on the client's page" do
    get admin_client_path(@maria)
    assert_select "a[href=?]", admin_service_request_path(@service_request), "Request for Weekly mowing"
    get admin_service_request_path(@service_request)
    assert_match "Request #{@service_request.number} · ", response.body # #591: its number heads the page
  end
end
