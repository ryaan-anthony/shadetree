require "test_helper"

# QTE-10: change orders through the pages. Change quote (the builder and its autosave), sending,
# applying a reduction (and its email), the client's approval and decline through the quote's link
# (token, staff viewers #491, another quote's or business's change order), the job's overrun and
# #505 notices, the list's "Change order sent", "Quote the rest", the activity, roles and tenancy.
class Admin::ChangeOrdersTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @business = businesses(:one)
    @business.update!(auto_create_jobs: false, quote_expiry_days: 30)
    @owner = users(:one)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "email", value: "pat@example.com" } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.assign_attributes(title: "Yard work", terms: "Pay within 14 days.")
      quote.sync_line_items([ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100" },
                              { "key" => "g", "name" => "Gutters", "quantity" => "1", "unit_price" => "200" } ])
      quote.save!
      quote.mark_sent!(by: @owner, channel: "link")
      quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
      quote.reload
    end
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def line(key) = as_business(@business) { @quote.line_items.find_by!(key:).reload }
  def order = as_business(@business) { @quote.change_orders.reload.last }
  def link = @link ||= as_business(@business) { @quote.reload.client_link! }

  # The builder's autosave: every line, as the form sends them.
  def save_rows(rows, discount: nil)
    current = as_business(@business) { order.current_line_items.to_h { [ _1.key, _1 ] } }
    lines = rows.each_with_index.to_h do |(key, values), index|
      item = current[key]
      [ index.to_s, { "key" => key, "name" => item&.name, "quantity" => item&.quantity_for_form, "unit_price" => item&.unit_price.to_s, "taxable" => "1",
                      "discount_kind" => "", "discount_value" => "" }.compact.merge(values) ]
    end
    patch admin_quote_change_order_path(@quote, order), params: { change_order: { lock_version: order.lock_version, lines_present: "1", lines:,
                                                                                  discount_kind: discount&.first.to_s, discount_value: discount&.last.to_s } }, as: :turbo_stream
  end

  test "Change quote opens the builder on the quote's lines; adding a line asks the client, and the email goes out" do
    get admin_quote_path(@quote)
    assert_select "#quote-change", /Change quote/
    post admin_quote_change_orders_path(@quote)
    assert_redirected_to edit_admin_quote_change_order_path(@quote, order)
    follow_redirect!
    assert_select "h1", "Change quote #{@quote.number}"
    assert_select "#line-name-t[readonly]", 1, "an approved line's name stays as approved"
    assert_select "#change-order-what", /Nothing has changed yet/

    save_rows({ "t" => {}, "g" => {}, "new1" => { "name" => "Stump grinding", "quantity" => "2", "unit_price" => "120" } })
    assert_response :success
    assert_match "Stump grinding added (2)", response.body
    assert_match "Send to client", response.body
    # PLT-28 (owner, 2026-12-21): under the total, and in the phone bar, refreshed by each save.
    assert_match %r{<turbo-stream action="update" target="builder-send">.*id="change-order-send"}m, response.body
    assert_match %r{<turbo-stream action="update" target="builder-send-bar">.*id="change-order-send-bar"}m, response.body

    post admin_quote_change_orders_path(@quote)
    assert_redirected_to edit_admin_quote_change_order_path(@quote, order), "the waiting draft opens again"

    get new_admin_quote_change_order_send_path(@quote, order)
    assert_select "input[name='quote_send[to]'][value=?]", "pat@example.com"
    assert_emails 1 do
      perform_enqueued_jobs do
        post admin_quote_change_order_send_path(@quote, order), params: { quote_send: { to: "pat@example.com", subject: "A change", message: "Hi Pat" } }
      end
    end
    assert_redirected_to admin_quote_path(@quote)
    assert_equal "sent", order.status
    mail = ActionMailer::Base.deliveries.last
    assert_match "Stump grinding added (2)", mail.text_part.body.to_s
    assert_match "New total: $1,440.00 (was $1,200.00)", mail.text_part.body.to_s
    assert_equal 0, as_business(@business) { UsageEvent.where(subject: @quote).count - 1 }, "a change order never counts toward the plan's quotes"

    get admin_quotes_path
    assert_select "#quote-#{@quote.uid}-change-order", "Change order sent"
    get admin_quote_path(@quote)
    assert_select "#quote-change-order-waiting", /Change order 1 sent/
    assert_select "#quote-change-orders", /Stump grinding added/
    assert_select "#quote-activity", /Change order 1 emailed by/
  end

  test "a reduction applies at once and emails the client the old and new total" do
    post admin_quote_change_orders_path(@quote)
    save_rows({ "t" => { "quantity" => "8" }, "g" => {} })
    assert_match "Apply and tell the client", response.body
    assert_emails 1 do
      perform_enqueued_jobs { post apply_admin_quote_change_order_path(@quote, order), params: { lock_version: order.lock_version } }
    end
    assert_redirected_to admin_quote_path(@quote)
    assert_match "was emailed the new total", flash[:notice]
    assert_equal [ 8, "applied" ], [ line("t").quantity.to_i, order.status ]
    mail = ActionMailer::Base.deliveries.last
    assert_equal "Your quote #{@quote.number} from #{@business.name} was updated", mail.subject
    assert_match(/Was: \$1,200\.00\s+Now: \$1,000\.00/, mail.text_part.body.to_s)
    get admin_quote_path(@quote)
    assert_select "#quote-revisions", /Rev 2.*Rev 1/m
    assert_select "#quote-activity", /Change order 1 applied by/
  end

  test "limits are shown in the builder and refused on apply" do
    as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: { line("t").id => "6" }) }
    post admin_quote_change_orders_path(@quote)
    save_rows({ "t" => { "quantity" => "5" }, "g" => {} })
    assert_match "go below 6: that much is booked", response.body
    post apply_admin_quote_change_order_path(@quote, order)
    assert_redirected_to edit_admin_quote_change_order_path(@quote, order)
    assert_match "can't go below 6", flash[:alert]
    assert_equal 10, line("t").quantity.to_i
  end

  test "the client approves on the quote's page with a typed name; the page then lists the change" do
    as_business(@business) do
      o = QuoteChangeOrder.start!(@quote, by: @owner)
      o.assign_rows([ { "key" => "t", "quantity" => "12" }, { "key" => "g" } ])
      o.update!(message: "You asked for the two by the shed.")
      o.mark_sent!(by: @owner, channel: "link")
    end
    sign_out @owner
    get client_link_path(link.token)
    assert_select "#change-order", /asks you to approve a change.*two by the shed.*Tree removal: 10 to 12.*Approved total\s*\$1,200\.00\s*Proposed\s*\+\$200\.00/m
    post approve_client_change_order_path(link.token), params: { change_order: order.uid, version: order.lock_version, quote_response: { signer_name: "" } }
    assert_response :unprocessable_content
    assert_select "#change-order-approve .error-text, #change-order-approve [aria-invalid=true]"
    post approve_client_change_order_path(link.token), params: { change_order: order.uid, version: order.lock_version, quote_response: { signer_name: "Pat Lee", terms_accepted: "1" } }
    assert_redirected_to client_link_path(link.token)
    assert_equal [ "approved", 12 ], [ order.status, line("t").quantity.to_i ]
    response_row = as_business(@business) { order.response }
    assert_equal [ "Pat Lee", "127.0.0.1", link.id ], [ response_row.signer_name, response_row.ip_address, response_row.client_link_id ]
    follow_redirect!
    assert_select "#change-order", false
    assert_select "#quote-changes", /Tree removal: 10 to 12,\s*\+\$200\.00,\s*approved by Pat Lee/m
    assert_select "#quote-progress-totals", /Approved\s*\$1,400\.00/m

    post approve_client_change_order_path(link.token), params: { change_order: order.uid, version: order.reload.lock_version, quote_response: { signer_name: "Pat Lee", terms_accepted: "1" } }
    assert_equal "This change has already been answered.", flash[:alert]
  end

  test "the client declines; an old page, an expired change and another quote's change order are refused" do
    as_business(@business) do
      o = QuoteChangeOrder.start!(@quote, by: @owner)
      o.assign_rows([ { "key" => "t", "quantity" => "12" }, { "key" => "g" } ])
      o.save!
      o.mark_sent!(by: @owner, channel: "link")
    end
    sign_out @owner
    post approve_client_change_order_path(link.token), params: { change_order: order.uid, version: order.lock_version - 1, quote_response: { signer_name: "Pat", terms_accepted: "1" } }
    assert_match "updated after you opened it", flash[:alert]

    other = as_business(@business) do
      quote = @quote.duplicate!(by: @owner)
      quote.mark_sent!(by: @owner, channel: "link")
      quote.record_response!(:approve, by: @owner, signer_name: "Pat", message: "Phone")
      quote.reload.client_link!
    end
    post approve_client_change_order_path(other.token), params: { change_order: order.uid, version: order.lock_version, quote_response: { signer_name: "Pat", terms_accepted: "1" } }
    assert_equal "This change isn't waiting for an answer any more.", flash[:alert], "another quote's change order isn't found through this link"
    assert_equal "sent", order.status

    travel 31.days do
      post approve_client_change_order_path(link.token), params: { change_order: order.uid, version: order.lock_version, quote_response: { signer_name: "Pat", terms_accepted: "1" } }
      assert_match "expired", flash[:alert]
    end
    travel_back
    post decline_client_change_order_path(link.token), params: { change_order: order.uid, version: order.lock_version, quote_response: { message: "Not now" } }
    assert_equal [ "declined", 10 ], [ order.status, line("t").quantity.to_i ]
    assert_equal "Not now", as_business(@business) { order.response.message }
  end

  test "#491: someone signed in to the business sees the change with the buttons off and can't answer" do
    as_business(@business) do
      o = QuoteChangeOrder.start!(@quote, by: @owner)
      o.assign_rows([ { "key" => "t", "quantity" => "12" }, { "key" => "g" } ])
      o.save!
      o.mark_sent!(by: @owner, channel: "link")
    end
    get client_link_path(link.token)
    assert_select "#change-order [inert] button", 2
    assert_select "#change-order form", false
    assert_select "#staff-viewer-change-order", /buttons are off while you're signed in/
    post approve_client_change_order_path(link.token), params: { change_order: order.uid, version: order.lock_version, quote_response: { signer_name: "Pat", terms_accepted: "1" } }
    assert_match "nothing was recorded", flash[:alert]
    assert_equal "sent", order.status
    get preview_admin_quote_path(@quote)
    assert_select "#change-order [inert] button", 2
  end

  test "a revoked link can't answer" do
    as_business(@business) do
      o = QuoteChangeOrder.start!(@quote, by: @owner)
      o.assign_rows([ { "key" => "t", "quantity" => "12" }, { "key" => "g" } ])
      o.save!
      o.mark_sent!(by: @owner, channel: "link")
    end
    as_business(@business) { link.revoke!(by: @owner) }
    sign_out @owner
    post approve_client_change_order_path(link.token), params: { change_order: order.uid, version: order.lock_version, quote_response: { signer_name: "Pat", terms_accepted: "1" } }
    assert_response :gone
    assert_equal "sent", order.status
  end

  test "a job's overrun and work added on site are offered to the client from the job" do
    job = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: { line("t").id => "10" }) }
    site = as_business(@business) { job.reload.add_site_line!(user: @owner, by: @owner, quantity: 1, name: "Fence repair").tap { _1.update!(unit_price: "600", price_pending: false) } }
    get admin_job_path(job)
    assert_select "#job-above-quote", false, "#642 (D2): it waits for the client, so it isn't billed above the quote"
    assert_select "#site-line-#{site.id} [data-status]", /Not billed until Pat Lee approves it/
    assert_select "#job-lines [data-held]", /not billed until Pat Lee approves it/
    assert_select "#job-work-done", /Work beyond quote #{@quote.number} is drafted|doesn't have/
    post admin_job_change_order_path(job)
    assert_redirected_to edit_admin_quote_change_order_path(@quote, order)
    assert_equal [ "work_done", job.id ], [ order.kind, order.job_id ]
    follow_redirect!
    assert_select "h1", "Extra work done on #{job.number}"
    assert_match "Fence repair added", response.body
  end

  test "#642: work added on site that the client declines isn't billed, and the job and client pages agree" do
    job = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: { line("t").id => "10" }) }
    item = as_business(@business) { CatalogItem.create!(name: "Refrigerant", unit: "each", unit_price: "95") }
    site = as_business(@business) { job.reload.add_site_line!(user: @owner, by: @owner, quantity: 2, catalog_item: item) }
    as_business(@business) { QuoteChangeOrder.draft_work_done!(job.reload, by: @owner) }
    get admin_job_path(job)
    assert_select "#site-line-#{site.id} [data-status]", /In a draft change order 1: not billed until Pat Lee approves it/
    as_business(@business) { order.mark_sent!(by: @owner, channel: "link") }
    get admin_job_path(job)
    assert_select "#site-line-#{site.id} [data-status]", /Waiting for Pat Lee to approve change order 1: not billed until they do/
    assert_select "#job-above-quote", false, "asked, so not above the quote unasked"

    sign_out @owner
    get client_link_path(link.token)
    assert_select "#change-order-figures", /Approved total\s*\$1,200\.00\s*Proposed\s*\+\$190\.00/m
    assert_select "#quote-still-expected", "$1,200.00"
    assert_select "#quote-progress-added", false
    post decline_client_change_order_path(link.token), params: { change_order: order.uid, version: order.lock_version, quote_response: { message: "Nobody asked me" } }
    follow_redirect!
    assert_select "#quote-still-expected", "$1,200.00"
    assert_select "#quote-progress-added", false

    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    as_business(@business) { job.reload.complete!(by: @owner) }
    get admin_job_path(job)
    assert_select "#site-line-#{site.id} [data-status]", /Pat Lee declined it: not billed/
    assert_select "#job-work-done", /declined change order 1.*nothing is billed/m
    post admin_job_invoices_path(job)
    invoice = as_business(@business) { job.reload.invoices.sole }
    assert_equal [ "Tree removal" ], as_business(@business) { invoice.line_items.map(&:name) }

    other = as_business(businesses(:two)) { Job.create!(client: Client.create!(display_name: "Other", contact_methods_attributes: [ { kind: "phone", value: "5550100" } ]), title: "Theirs") }
    assert_not_found_across_businesses { post admin_job_invoices_path(other) }
  end

  # #642, D2 (Blue Lagoon): chemicals the quote shows as used bill straight away; a line the office
  # adds with Edit items waits for the client.
  test "#642 D2: the quote shows a Billed as used service, the job bills it; an Edit items line waits" do
    chemicals = as_business(@business) { CatalogItem.create!(name: "Chemicals", unit: "each", unit_price: "12", billed_as_used: true) }
    quote = as_business(@business) do
      quote = Quote.start(client: @quote.client, created_by: @owner)
      quote.sync_line_items([ { "key" => "p", "name" => "Pool service", "quantity" => "1", "unit_price" => "45" },
                              { "key" => "c", "name" => "Chemicals", "quantity" => "1", "unit" => "each", "unit_price" => "12", "catalog_item" => chemicals.uid } ])
      quote.save!
      quote.mark_sent!(by: @owner, channel: "link")
      quote
    end
    get client_link_path(as_business(@business) { quote.reload.client_link! }.token)
    assert_select ".quote-doc-lines tbody tr:nth-child(2)", /Chemicals\s*As used\s*\$12\.00 \/ each\s*Billed as used/m
    assert_select ".quote-totals-total", /\$45\.00/

    job = as_business(@business) do
      quote.reload.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
      Job.from_quote!(quote.reload, by: @owner, picks: { quote.line_items.find_by!(key: "p").id => "1" })
    end
    patch admin_job_path(job), params: { job: { line_items_attributes: {
      "0" => { id: as_business(@business) { job.line_items.sole.id }, name: "Pool service", quantity: "1", unit_price: "45" },
      "1" => { catalog_item_uid: chemicals.uid, name: "Chemicals", quantity: "3", unit_price: "12" },
      "2" => { name: "Filter", quantity: "1", unit_price: "60" }
    } } }
    used, filter = as_business(@business) { [ job.line_items.find_by!(name: "Chemicals"), job.line_items.find_by!(name: "Filter") ] }
    get admin_job_path(job)
    assert_select "#site-line-#{used.id} [data-status]", /Billed as used, at the price quote #{quote.number} shows/
    assert_select "#site-line-#{filter.id} [data-status]", /Not billed until Pat Lee approves it/
    assert_select "#job-value", "$81.00", "the pool service and the chemicals; the filter waits"
    assert_select "#job-work-done", /hasn't approved it/
    assert_select "#job-above-quote", false
  end

  test "extra found once the job is complete can be offered from the job" do
    job = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: { line("t").id => "10", line("g").id => "1" }).tap { _1.reload.complete!(by: @owner) } }
    get admin_job_path(job)
    assert_select "#job-extra-work form[action=?]", admin_job_change_order_path(job)
    post admin_job_change_order_path(job)
    assert_redirected_to edit_admin_quote_change_order_path(@quote, order)
    assert_equal "work_done", order.kind
  end

  test "Quote the rest starts a new draft for what was done short" do
    job = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: { line("t").id => "6" }) }
    as_business(@business) { job.reload.complete!(by: @owner, done: { job.line_items.sole.id => "4" }) }
    get admin_quote_path(@quote)
    assert_select "#quote-the-rest form[action=?]", quote_the_rest_admin_quote_path(@quote)
    post quote_the_rest_admin_quote_path(@quote)
    copy = as_business(@business) { Quote.find_by!(rest_of_quote_id: @quote.id) }
    assert_redirected_to edit_admin_quote_path(copy)
    assert_equal [ [ "Tree removal", 2 ] ], as_business(@business) { copy.line_items.map { [ _1.name, _1.quantity.to_i ] } }
  end

  test "a technician who quotes their assigned requests quotes the rest of a job they're on, as their own draft" do
    job = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: { line("t").id => "6" }) }
    tech = member_with_role(:technician)
    visit = as_business(@business) do
      v = job.visits.create!(scheduled_on: @business.today, timing: "anytime", duration_minutes: 60)
      v.assignments.create!(user: tech)
      job.reload.complete!(by: @owner, done: { job.line_items.sole.id => "4" })
      v
    end
    sign_out @owner
    sign_in tech
    post switch_admin_business_path, params: { business: @business.uid }
    post quote_the_rest_admin_my_visit_path(visit)
    copy = as_business(@business) { Quote.find_by!(rest_of_quote_id: @quote.id) }
    assert_redirected_to edit_admin_quote_path(copy)
    assert_equal tech.id, copy.created_by_id
    get edit_admin_quote_path(copy)
    assert_response :success, "it's their own draft (QTE-07)"
  end

  test "office access makes, sends and applies change orders; technicians can't" do
    assert_permission_matrix(owner: true, admin: true, technician: false) { post admin_quote_change_orders_path(@quote) }
    assert_permission_matrix(technician: false) { get edit_admin_quote_change_order_path(@quote, order) }
    assert_permission_matrix(technician: false) { get new_admin_quote_change_order_send_path(@quote, order) }
    assert_permission_matrix(technician: false) { post admin_quote_change_order_send_path(@quote, order), params: { channel: "link" } }
    assert_permission_matrix(technician: false) { post apply_admin_quote_change_order_path(@quote, order) }
    assert_permission_matrix(technician: false) { post quote_the_rest_admin_quote_path(@quote) }
  end

  test "another business's quotes and change orders are not found" do
    post admin_quote_change_orders_path(@quote)
    mine = order
    sign_out @owner
    sign_in users(:two)
    post switch_admin_business_path, params: { business: businesses(:two).uid }
    assert_not_found_across_businesses { post admin_quote_change_orders_path(@quote) }
    assert_not_found_across_businesses { get edit_admin_quote_change_order_path(@quote, mine) }
    assert_not_found_across_businesses { post apply_admin_quote_change_order_path(@quote, mine) }
    assert_not_found_across_businesses { post admin_quote_change_order_send_path(@quote, mine), params: { channel: "link" } }
  end

  test "a closed quote has no Change quote" do
    as_business(@business) { @quote.update_columns(closed_at: Time.current) }
    get admin_quote_path(@quote)
    assert_select "#quote-change", false
    post admin_quote_change_orders_path(@quote)
    assert_match "is closed", flash[:alert]
  end

  def sent_order(quantity: "12")
    as_business(@business) do
      o = QuoteChangeOrder.start!(@quote.reload, by: @owner)
      o.assign_rows([ { "key" => "t", "quantity" => quantity }, { "key" => "g" } ])
      o.save!
      o.mark_sent!(by: @owner, channel: "link")
      o.reload
    end
  end

  test "Mark approved for a phone approval appears only when the business allows it" do
    o = sent_order
    get admin_quote_change_order_path(@quote, o)
    assert_select "#change-order-mark-approved", false
    post approve_admin_quote_change_order_path(@quote, o), params: { quote_response: { signer_name: "Pat Lee", message: "Phone" } }
    assert_match "Turn on", flash[:alert]
    assert_equal "sent", order.status

    patch admin_business_path(tab: "documents"), params: { business: { staff_approve_change_orders: "1" } }
    assert @business.reload.staff_approve_change_orders
    get admin_quote_change_order_path(@quote, o)
    assert_select "#change-order-mark-approved", /Mark approved/
    post approve_admin_quote_change_order_path(@quote, o), params: { quote_response: { signer_name: "Pat Lee", message: "Phone" } }
    assert_match "updated after you opened it", flash[:alert], "a form without a version is old"
    assert_equal "sent", order.status
    post approve_admin_quote_change_order_path(@quote, o), params: { version: o.lock_version, quote_response: { signer_name: "Pat Lee", message: "" } }
    assert_response :unprocessable_content
    post approve_admin_quote_change_order_path(@quote, o), params: { version: o.lock_version, quote_response: { signer_name: "Pat Lee", message: "Agreed on the phone" } }
    assert_redirected_to admin_quote_path(@quote)
    assert_equal [ "approved", 12 ], [ order.status, line("t").quantity.to_i ]
    response_row = as_business(@business) { order.response }
    assert_equal [ @owner.id, "Agreed on the phone" ], [ response_row.recorded_by_id, response_row.message ]
    get admin_quote_change_order_path(@quote, o)
    assert_select "#change-order-history", /Marked approved by .* for Pat Lee/
  end

  test "Mark approved: office roles only" do
    @business.update!(staff_approve_change_orders: true)
    o = sent_order
    assert_permission_matrix(technician: false) { post approve_admin_quote_change_order_path(@quote, o), params: { quote_response: { signer_name: "Pat", message: "Phone" } } }
    assert_permission_matrix(admin: true) { post approve_admin_quote_change_order_path(@quote, o), params: { version: o.lock_version, quote_response: { signer_name: "Pat", message: "Phone" } } }
    assert_equal "approved", order.status
  end

  test "a change that can't apply when the client approves tells them plainly and tells the office why" do
    o = sent_order(quantity: "12")
    sign_out @owner
    # Something changed meanwhile so it can't apply (stood in for here).
    QuoteChangeOrder.class_eval { alias_method :__apply, :apply!; define_method(:apply!) { |**| raise QuoteChangeOrder::Refused, "Gutters is billed for more than it would then be worth." } }
    post approve_client_change_order_path(link.token), params: { change_order: o.uid, version: order.lock_version, quote_response: { signer_name: "Pat Lee", terms_accepted: "1" } }
    assert_redirected_to client_link_path(link.token)
    assert_equal "This change can't be approved right now. #{@business.name} has been told and will be in touch.", flash[:alert]
    assert_no_match "Gutters", flash[:alert]
    assert_match "can't apply", as_business(@business) { Notification.where(kind: "change_order_blocked").order(:id).last.title }
    assert_equal "sent", order.status
  ensure
    QuoteChangeOrder.class_eval { alias_method :apply!, :__apply; remove_method :__apply } if QuoteChangeOrder.private_method_defined?(:__apply) || QuoteChangeOrder.method_defined?(:__apply)
  end

  test "completing with more than the quote has says what happened to the extra" do
    job = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: { line("t").id => "10" }) }
    patch complete_admin_job_path(job), params: { done: { as_business(@business) { job.line_items.sole.id }.to_s => "12" } }
    assert_match "drafted as change order 1", flash[:notice]

    other = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: { line("g").id => "1" }) }
    patch complete_admin_job_path(other), params: { done: { as_business(@business) { other.line_items.sole.id }.to_s => "2" } }
    assert_match "one change order waits at a time", flash[:notice]
  end

  test "the link outlives a change order's answer-by date, and a page view writes nothing" do
    o = sent_order
    assert_operator link.reload.expires_at, :>=, o.expires_on.in_time_zone(@business.time_zone).end_of_day
    travel 31.days do
      sign_out @owner
      get client_link_path(link.token)
      assert_select "#change-order", false
      assert_equal "sent", order.status, "lapses only when the next change starts"
    end
  end

  test "Quote the rest twice opens the same draft" do
    job = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: { line("t").id => "6" }) }
    as_business(@business) { job.reload.complete!(by: @owner, done: { job.line_items.sole.id => "4" }) }
    post quote_the_rest_admin_quote_path(@quote)
    post quote_the_rest_admin_quote_path(@quote)
    assert_equal 1, as_business(@business) { Quote.where(rest_of_quote_id: @quote.id).count }
  end

  test "the client sees which work keeps its price, so the change's total adds up" do
    job = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: { line("t").id => "4" }).tap { _1.reload.complete!(by: @owner) } }
    assert job
    as_business(@business) do
      o = QuoteChangeOrder.start!(@quote.reload, by: @owner)
      o.assign_rows([ { "key" => "t", "unit_price" => "120" }, { "key" => "g" } ])
      o.save!
      o.mark_sent!(by: @owner, channel: "link")
    end
    sign_out @owner
    get client_link_path(link.token)
    assert_select "#change-order [data-kept]", /Tree removal: 4 done or billed keep their price of \$100\.00/
    assert_select "#change-order-figures", /Approved total\s*\$1,200\.00\s*Proposed\s*\+\$120\.00/m
    assert_equal [ "Tree removal: 4 done or billed keep their price of $100.00" ], as_business(@business) { order.snapshot["kept"] }
  end

  # #579: a change order amends a quote the client already approved, like a resend, so it still
  # goes out while the team is over the plan's size (only new quotes wait).
  test "a change order is still sent while the team is over the plan's size" do
    2.times { member_with_role(:technician) } # 3 people on Free's 2
    assert TeamLimit.frozen?(@business)
    post admin_quote_change_orders_path(@quote)
    save_rows({ "t" => {}, "g" => {}, "new1" => { "name" => "Stump grinding", "quantity" => "2", "unit_price" => "120" } })
    assert_emails 1 do
      perform_enqueued_jobs do
        post admin_quote_change_order_send_path(@quote, order), params: { quote_send: { to: "pat@example.com", subject: "A change", message: "Hi Pat" } }
      end
    end
    assert_equal "sent", order.status
  end

  test "PLT-26: a locked line with no description says Description, not Add a description" do
    as_business(@business) { QuoteChangeOrder.start!(@quote, by: @owner) }
    get edit_admin_quote_change_order_path(@quote, order)
    assert_response :success
    locked = css_select("#line-t summary").first
    assert_equal "Description", locked.at_css(".quote-line-more-empty").text.squish
    assert_select ".quote-line-more-empty", text: "Add a description" # the template for a new line
  end
end
