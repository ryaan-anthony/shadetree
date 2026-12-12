require "test_helper"

# #618 (ACC-05): a first session from quote to payment. "Try it on yourself" sends a test quote (or,
# with Quotes off, a test invoice) to the member through the normal send page; they approve it
# through the real client link; it counts like any quote; lists label it "Test"; one click
# archives it. The checklist carries on past the first send, each step linking to the next action.
# A test goes only to the member's sign-in email, only they can answer it, and the funnel's
# milestones ignore it (review of #635).
class Admin::FirstSessionTest < ActionDispatch::IntegrationTest
  setup do
    use_fake_payment_gateway(configured: false)
    @business = businesses(:one)
    @business.update!(email: "office@example.com", onboarded_at: nil)
    @owner = users(:one)
    as_business(@business) { CatalogItem.create!(name: "Weekly mowing", unit: "visit", unit_price: "45") }
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def tester = as_business(@business) { Client.test_clients.sole }
  def used = as_business(@business) { Entitlements.for(@business).used(:clients_served) }

  def send_test_quote
    post admin_test_quote_path
    quote = as_business(@business) { Quote.where(client: tester).order(:id).last }
    assert_redirected_to new_admin_quote_send_path(quote, from: "setup")
    post admin_quote_send_path(quote), params: { from: "setup", quote_send: { to: @owner.email, subject: "Your quote", message: "Hi" } }
    assert_redirected_to admin_root_path
    quote
  end

  test "a test quote: the client is the member, the send page is the normal one, and it goes to their sign-in email" do
    get admin_root_path
    assert_select "#setup-try-it form[action=?] button", admin_test_quote_path, /Send a test quote to yourself/
    assert_select "#setup-try-it a[href=?]", admin_sample_quote_path

    post admin_test_quote_path
    client = tester
    assert_equal [ @owner.full_name, [ @owner.email ] ], [ client.display_name, as_business(@business) { client.emails.map(&:value) } ]
    quote = as_business(@business) { client.quotes.sole }
    assert quote.draft?
    assert_equal [ "Weekly mowing" ], as_business(@business) { quote.line_items.map(&:name) }, "made from the business's own prices"
    follow_redirect!
    assert_select "#quote_send_to[value=?][readonly]", @owner.email
    assert_select "#quote_send_cc", 0, "no CC on a test"
    assert_select "form[action=?] input[name=channel][value=link]", admin_quote_send_path(quote), 0, "no link to hand out"
    assert_select "#try-it-yourself", 0, "not offered for the test quote itself"

    post admin_quote_send_path(quote), params: { from: "setup", quote_send: { to: @owner.email, subject: "Your quote", message: "Hi" } }
    assert as_business(@business) { quote.reload.sent? }
    assert_equal [ @owner.email, "quote_sent" ], as_business(@business) { EmailMessage.last.then { [ _1.to, _1.kind ] } }
    assert_equal 1, used, "the test client counts as a client served (owner, 2026-12-09)"
    assert_nil @business.reload.first_quote_sent_at, "but isn't the business's first quote in the funnel (SF9)"
    get admin_root_path
    assert_select "#setup-quote .sr-only", "Done:", "the checklist ticks it, like any quote"

    # A second try reuses the same test client, and an unsent test draft.
    post admin_test_quote_path
    post admin_test_quote_path
    assert_equal 1, as_business(@business) { Client.test_clients.count }
    assert_equal 2, as_business(@business) { tester.quotes.count }
  end

  test "the member approves their test quote through the real client link while signed in; a real client's link still refuses" do
    quote = send_test_quote
    get admin_root_path
    assert_select "#setup-approved", /Open the email we sent to #{Regexp.escape(@owner.email)} and approve it/
    assert_select "#setup-approved a[href=?]", admin_quote_path(quote, from: "setup"), "Open the quote"

    link = as_business(@business) { quote.client_link! }
    get client_link_path(link.token)
    assert_select "#staff-viewer-banner", 0, "they're the client here"
    assert_select "form[action=?]", approve_client_quote_path(link.token)
    post approve_client_quote_path(link.token), params: { version: as_business(@business) { quote.reload.lock_version }, quote_response: { signer_name: @owner.full_name, terms_accepted: "1" } }
    assert_equal "approved", as_business(@business) { quote.reload.status }
    assert_nil @business.reload.first_quote_approved_at, "activation is the first real client (SF9)"
    follow_redirect!
    assert_select "#test-member-back[href=?]", admin_root_path(anchor: "setup-schedule"), "Back to Shadetree: schedule the job"

    # The checklist moves on to the approved quote's job (made automatically: auto_create_jobs).
    assert @business.auto_create_jobs
    get admin_root_path
    assert_select "#setup-approved .sr-only", "Done:"
    job = as_business(@business) { quote.jobs.sole }
    assert_select "#setup-schedule a[href=?]", new_admin_job_visit_path(job, from: "setup"), "Schedule it"
    assert_select "#setup-try-it form[action=?]", admin_test_quote_path, { count: 0 }, "tried: no longer offered"

    # A real client's quote still can't be answered by a signed-in member (#491).
    real = as_business(@business) do
      maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      Quote.start(client: maria).tap { _1.sync_line_items([ { "key" => "a", "name" => "Mowing", "quantity" => "1", "unit_price" => "40" } ]) }.tap(&:save!)
           .tap { _1.mark_sent!(by: @owner, channel: "link") }
    end
    real_link = as_business(@business) { real.client_link! }
    get client_link_path(real_link.token)
    assert_select "#staff-viewer-banner"
    post approve_client_quote_path(real_link.token), params: { version: as_business(@business) { real.reload.lock_version }, quote_response: { signer_name: "Ryan", terms_accepted: "1" } }
    assert_equal "sent", as_business(@business) { real.reload.status }
  end

  test "another member can't answer the owner's test quote, nor send it" do
    quote = send_test_quote
    link = as_business(@business) { quote.client_link! }
    sign_in member_with_role(:admin)
    post switch_admin_business_path, params: { business: @business.uid }
    get client_link_path(link.token)
    assert_select "#staff-viewer-banner"
    post approve_client_quote_path(link.token), params: { version: as_business(@business) { quote.reload.lock_version }, quote_response: { signer_name: "Admin", terms_accepted: "1" } }
    assert_equal "sent", as_business(@business) { quote.reload.status }

    post admin_quote_send_path(quote), params: { quote_send: { to: @owner.email, subject: "Again", message: "Hi" } }
    assert_redirected_to new_admin_quote_send_path(quote)
    assert_match(/another member's/, flash[:alert])
  end

  test "a test goes only to the member's own sign-in email: another address, CC or a link is refused" do
    post admin_test_quote_path
    quote = as_business(@business) { tester.quotes.sole }
    post admin_quote_send_path(quote), params: { quote_send: { to: "someone@example.com", subject: "Hi", message: "Hi" } }
    assert_match(/only to your own sign-in email/, flash[:alert])
    post admin_quote_send_path(quote), params: { quote_send: { to: @owner.email, cc: "boss@example.com", subject: "Hi", message: "Hi" } }
    assert_match(/without CC/, flash[:alert])
    post admin_quote_send_path(quote), params: { channel: "link" }
    assert_match(/no link to send/, flash[:alert])
    assert as_business(@business) { quote.reload.draft? }, "nothing went out"

    # Its email can't be changed, added to or removed.
    contact = as_business(@business) { tester.contact_methods.sole }
    patch admin_client_path(tester), params: { client: { display_name: "Me", contact_methods_attributes: { "0" => { id: contact.id, kind: "email", value: "elsewhere@example.com" } } } }
    assert_response :unprocessable_content
    assert_equal @owner.email, as_business(@business) { contact.reload.value }
    assert_not as_business(@business) { tester.update(contact_methods_attributes: [ { kind: "email", value: "more@example.com" } ]) }

    # Invoices too.
    invoice = as_business(@business) { Invoice.start(client: tester).tap { _1.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "10" } ]) }.tap(&:save!) }
    post admin_invoice_send_path(invoice), params: { invoice_send: { to: "someone@example.com", subject: "Hi", message: "Hi" } }
    assert_match(/only to your own sign-in email/, flash[:alert])
    get new_admin_invoice_send_path(invoice)
    assert_select "#invoice_send_to[value=?][readonly]", @owner.email
    assert_equal "draft", as_business(@business) { invoice.reload.status }
  end

  test "with auto-made jobs off, the schedule step books the approved quote's job, and comes back Home" do
    @business.update!(auto_create_jobs: false)
    quote = send_test_quote
    as_business(@business) { quote.reload.record_response!(:approve, by: @owner, signer_name: @owner.full_name, message: "Phone") }
    get admin_root_path
    assert_select "#setup-schedule a[href=?]", new_admin_quote_job_path(quote, from: "setup"), "Book the job"
    get new_admin_quote_job_path(quote, from: "setup")
    assert_select "#job-picker input[name=from][value=setup]"
  end

  test "the checklist goes on past the first send to scheduling and payment, each step to the next action" do
    quote = send_test_quote
    as_business(@business) { quote.reload.record_response!(:approve, by: @owner, signer_name: @owner.full_name, message: "Phone") }
    job = as_business(@business) { quote.jobs.reload.first || Job.create!(client: tester, quote:, title: "Mowing") }
    get admin_root_path
    assert_select ".card", /4 of 6 done/
    assert_select "#setup-schedule a[href=?]", new_admin_job_visit_path(job, from: "setup")
    get new_admin_job_visit_path(job, from: "setup")
    assert_select "input[name=from][value=setup]"

    as_business(@business) { job.visits.new(scheduled_on: @business.today + 1, timing: "anytime", duration_minutes: 60).schedule!(by: @owner) }
    get admin_root_path
    assert_select ".card", /5 of 6 done/
    assert_select "#setup-payment", /Record a payment \(or get paid online\)/
    assert_select "#setup-payment a[href=?]", admin_job_path(job), "Invoice the job"

    invoice = as_business(@business) do
      Invoice.start(client: tester).tap { _1.sync_line_items([ { "key" => "a", "name" => "Mowing", "quantity" => "1", "unit_price" => "45" } ]) }.tap(&:save!)
    end
    get admin_root_path
    assert_select "#setup-payment a[href=?]", new_admin_invoice_send_path(invoice, from: "setup"), "Send the invoice"
    as_business(@business) { invoice.mark_sent!(by: @owner, channel: "link") }
    get admin_root_path
    assert_select "#setup-payment a[href=?]", new_admin_invoice_payment_path(invoice, from: "setup"), "Record a payment"
    get new_admin_invoice_payment_path(invoice, from: "setup")
    assert_select "input[name=from][value=setup]"

    post admin_invoice_payments_path(invoice), params: { from: "setup", payment: { amount: "45", received_on: @business.today.iso8601, payment_method: "cash" } }
    assert_redirected_to admin_root_path, "back Home"
    get admin_root_path
    assert_select "h2", { text: /Set up your business/, count: 0 }
    assert_select "#setup-checklist h2", "You're set up"
    assert_select "#setup-try-it form[action=?] button", admin_archive_test_client_path(tester), "Archive test client"
  end

  test "from the first quote's send page, a copy goes to the member; not once a quote has been sent" do
    maria = as_business(@business) { Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ]) }
    draft = as_business(@business) { Quote.start(client: maria).tap { _1.sync_line_items([ { "key" => "a", "name" => "Hedges", "quantity" => "2", "unit_price" => "30" } ]) }.tap(&:save!) }
    get new_admin_quote_send_path(draft)
    assert_select "#try-it-yourself form[action=?]", admin_test_quote_path
    assert_select "#try-it-yourself input[name=like][value=?]", draft.uid

    post admin_test_quote_path, params: { like: draft.uid }
    copy = as_business(@business) { tester.quotes.sole }
    assert_redirected_to new_admin_quote_send_path(copy, from: "setup")
    assert_equal [ [ "Hedges", 2 ] ], as_business(@business) { copy.line_items.map { [ _1.name, _1.quantity.to_i ] } }
    assert as_business(@business) { draft.reload.draft? }, "the real one waits"

    post admin_quote_send_path(copy), params: { quote_send: { to: @owner.email, subject: "Test", message: "Hi" } }
    get new_admin_quote_send_path(draft)
    assert_select "#try-it-yourself", 0, "once a quote has gone out"
  end

  test "lists label the test client's work Test; one click archives the client and its quotes" do
    quote = send_test_quote
    as_business(@business) { Quote.start(client: tester).tap { _1.sync_line_items([ { "key" => "a", "name" => "Draft", "quantity" => "1", "unit_price" => "5" } ]) }.tap(&:save!) }
    get admin_clients_path
    assert_select "#client-#{tester.uid} .badge", "Test"
    get admin_quotes_path
    assert_select "#quote-#{quote.uid} .badge", "Test"
    get admin_client_path(tester)
    assert_select "#test-client-banner form[action=?]", admin_archive_test_client_path(tester)

    patch admin_archive_test_client_path(tester)
    assert_response :redirect
    follow_redirect!
    assert_match(/Test client archived \(1 quote archived, 1 draft deleted\)/, flash[:notice])
    client = as_business(@business) { Client.test_clients.sole }
    assert client.archived?
    assert as_business(@business) { quote.reload.archived? }
    assert_equal 1, as_business(@business) { client.quotes.count }, "the never-sent draft is deleted"
  end

  test "only a test client can be archived this way, and only in the business it belongs to" do
    maria = as_business(@business) { Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ]) }
    assert_not_found_across_businesses { patch admin_archive_test_client_path(maria) }
    assert_not as_business(@business) { maria.reload.archived? }

    other = businesses(:two)
    theirs = as_business(other) { Client.create!(display_name: "Them", test_client: true, contact_methods_attributes: [ { kind: "email", value: "them@example.com" } ]) }
    assert_not_found_across_businesses { patch admin_archive_test_client_path(theirs) }
    assert_not as_business(other) { theirs.reload.archived? }
  end

  test "at Free's clients-served limit the test quote waits like any new client's" do
    limit = as_business(@business) { Entitlements.for(@business).limit(:clients_served) }
    assert_equal 10, limit, "Free"
    as_business(@business) do
      limit.times do |n|
        client = Client.create!(display_name: "Client #{n}", contact_methods_attributes: [ { kind: "phone", value: "555010#{format("%04d", n)}" } ])
        Quote.start(client:).tap { _1.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "10" } ]) }.tap(&:save!)
             .mark_sent!(by: @owner, channel: "link")
      end
    end
    post admin_test_quote_path
    quote = as_business(@business) { tester.quotes.sole }
    post admin_quote_send_path(quote), params: { quote_send: { to: @owner.email, subject: "Your quote", message: "Hi" } }
    assert as_business(@business) { quote.reload.draft? }, "refused: it counts"
  end

  test "with Quotes off, a test job booked today and its invoice, walking the checklist's steps" do
    @business.update!(quotes_enabled: false)
    get admin_root_path
    assert_select "#setup-try-it form[action=?] button", admin_test_invoice_path, /Send a test invoice to yourself/
    assert_select "#setup-try-it a[href=?]", admin_sample_quote_path, { count: 0 }
    post admin_test_invoice_path
    invoice = as_business(@business) { tester.invoices.sole }
    assert_redirected_to new_admin_invoice_send_path(invoice, from: "setup")
    assert_match(/see what they get, then record a payment/, flash[:notice], "no online payments promised without them")
    job = as_business(@business) { tester.jobs.sole }
    assert_equal [ @business.today ], as_business(@business) { job.visits.map(&:scheduled_on) }
    follow_redirect!
    assert_select "#invoice_send_to[value=?][readonly]", @owner.email
    post admin_invoice_send_path(invoice), params: { from: "setup", invoice_send: { to: @owner.email, subject: "Your invoice", message: "Hi" } }
    assert_redirected_to admin_root_path
    get admin_root_path
    %w[job schedule invoice].each { assert_select "#setup-#{_1} .sr-only", "Done:" }
    assert_select "#setup-try-it form[action=?]", admin_test_invoice_path, { count: 0 }, "tried"
    assert_nil @business.reload.first_invoice_sent_at, "not a funnel milestone"

    post admin_test_quote_path
    assert_redirected_to admin_root_path
    assert_equal 0, as_business(@business) { tester.quotes.count }
  end

  test "an unconfirmed member is told to confirm first, with Resend confirmation" do
    @owner.update_columns(confirmed_at: nil)
    get admin_root_path
    assert_select "#try-it-confirm form[action=?]", resend_users_confirmation_path
    assert_select "#setup-try-it form[action=?]", admin_test_quote_path, 0
  end

  test "a member who leaves takes their test client's name and email with them" do
    admin = member_with_role(:admin)
    sign_in admin
    post switch_admin_business_path, params: { business: @business.uid }
    post admin_test_quote_path
    client = tester
    membership = @business.business_users.find_by!(user: admin)
    membership.deactivate!(by: @owner)
    client = as_business(@business) { client.reload }
    assert client.archived?
    assert_equal TestClient::FORMER_MEMBER_NAME, client.display_name
    assert_empty as_business(@business) { client.contact_methods.to_a }
  end

  test "technicians can't make test quotes" do
    sign_in member_with_role(:technician)
    post switch_admin_business_path, params: { business: @business.uid }
    post admin_test_quote_path
    assert_response :forbidden
    assert_equal 0, as_business(@business) { Client.test_clients.count }
  end
end
