require "test_helper"

# BIL-03, #615: the plan meters clients served (a quote sent, a visit scheduled or an invoice sent).
# A notice approaching the limit; at it, only the first such action for a client not yet served
# this period waits, with no grace (drafts keep working, resends and revisions never count, and
# clients already served keep working); requests and payments are never blocked; the team size
# shows an upgrade prompt; a downgrade loses features, not data.
class Admin::ClientLimitsTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 11, 23, 15)
    @business = businesses(:one)
    @business.update!(email: "office@example.com")
    @owner = users(:one)
    @maria = client("Maria Lopez")
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def client(name) = as_business(@business) { Client.create!(display_name: name, contact_methods_attributes: [ { kind: "email", value: "#{name.parameterize}@example.com" } ]) }

  def draft(for_client = @maria)
    as_business(@business) do
      Quote.start(client: for_client).tap do |quote|
        quote.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ])
        quote.save!
      end
    end
  end

  def draft_invoice(for_client)
    as_business(@business) do
      Invoice.start(client: for_client).tap do |invoice|
        invoice.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ])
        invoice.update!(tax_rates: [])
      end
    end
  end

  # Serves `count` new clients, each with one quote sent.
  def served(count) = count.times.map { |n| draft(client("Client #{n} #{SecureRandom.hex(2)}")).tap { |quote| as_business(@business) { quote.mark_sent!(by: @owner, channel: "link") } } }

  def used = as_business(@business) { Entitlements.for(@business).used(:clients_served) }

  # Skips a controller's page check for one block, so the re-check inside the transaction (under
  # the business lock) is what refuses; the callback chain itself is untouched.
  def skipping_page_check(controller, name)
    controller.class_eval { alias_method :"original_#{name}", name; define_method(name) { nil } }
    yield
  ensure
    controller.class_eval { alias_method name, :"original_#{name}"; remove_method :"original_#{name}" }
  end

  def pay(invoice, amount: "100") = post(admin_invoice_payments_path(invoice), params: { payment: { amount:, received_on: @business.today.iso8601, payment_method: "cash" } })

  test "a client counts once in a period, whatever they get: quotes, visits and invoices" do
    2.times { draft.tap { |quote| as_business(@business) { quote.mark_sent!(by: @owner, channel: "link") } } }
    as_business(@business) do
      job = Job.create!(client: @maria, title: "Mowing")
      job.visits.build(scheduled_on: @business.today + 1, timing: "anytime").schedule!(by: @owner)
    end
    draft_invoice(@maria).then { |invoice| as_business(@business) { invoice.mark_sent!(by: @owner, channel: "link") } }
    assert_equal 1, used
    assert_equal 4, as_business(@business) { UsageEvent.where(client: @maria).count }, "each is recorded, for the history"

    travel 1.month
    assert_equal 0, used, "a new period starts from none"
  end

  test "approaching: a notice with usage and the reset date; owners see plans, admins are told to ask" do
    served(8) # 80% of Free's 10
    quote = draft
    get edit_admin_quote_path(quote)
    assert_select "#client-limit-notice.banner-warning", /served 8 of the 10 clients your Free plan includes this period. You can serve 2 more before your count resets on/
    assert_select "#client-limit-notice a[href=?]", admin_plan_path
    get admin_root_path
    assert_select "#client-limit-notice"
    assert_select "#clients-served-usage", "8"

    sign_out :user
    admin = member_with_role("admin", business: @business)
    sign_in admin
    post switch_admin_business_path, params: { business: @business.uid }
    get new_admin_quote_send_path(quote)
    assert_select "#client-limit-notice", /Ask John about a bigger plan/
    assert_select "#client-limit-notice a[href=?]", admin_plan_path, 0
  end

  test "at the limit a new client's quote waits; drafts save, clients already served keep working, and resends still work" do
    first = served(9).first
    last = draft
    post admin_quote_send_path(last), params: { channel: "link" }
    assert_equal "sent", as_business(@business) { last.reload.status }, "the 10th client of 10 is served"

    newcomer = client("Ana Diaz")
    blocked = draft(newcomer)
    get new_admin_quote_send_path(blocked)
    assert_select "#client-limit-notice.banner-danger", /You've served the 10 clients your Free plan includes this period. Clients you've already served keep working. New clients can wait until/
    assert_select "form[action=?]", admin_quote_send_path(blocked), 0, "the send options give way to the explanation"
    post admin_quote_send_path(blocked), params: { channel: "link" }
    assert_redirected_to new_admin_quote_send_path(blocked)
    assert_match "Your Free plan includes 10 clients a month, and you've reached it", flash[:alert]
    assert flash[:upgrade], "the toast links to the plans"
    follow_redirect!
    assert_select ".toast a[href=?]", admin_plan_path, text: "See plans"
    assert_equal "draft", as_business(@business) { blocked.reload.status }
    patch admin_quote_path(blocked), params: { quote: { title: "Still editable", lock_version: as_business(@business) { blocked.reload.lock_version } } }, as: :turbo_stream
    assert_equal "Still editable", as_business(@business) { blocked.reload.title }

    another = draft # Maria was served: her next quote goes out
    get new_admin_quote_send_path(another)
    assert_select "#client-limit-notice", 0, "no notice for a client already served"
    post admin_quote_send_path(another), params: { channel: "link" }
    assert_equal "sent", as_business(@business) { another.reload.status }

    post admin_quote_send_path(first), params: { channel: "link" }
    assert_match "marked as sent", flash[:notice], "a quote already sent can be sent again"
    as_business(@business) { first.reload.revise!(by: @owner) }
    post admin_quote_send_path(first), params: { channel: "link" }
    assert_equal "sent", as_business(@business) { first.reload.status }, "a revision of a sent quote goes out at the limit"
    assert_equal [ 10, :blocked ], as_business(@business) { [ used, Entitlements.for(@business).client_serving ] }, "and nothing counts twice"

    @business.update!(plan: plans(:pro))
    post admin_quote_send_path(blocked), params: { channel: "link" }
    assert_equal "sent", as_business(@business) { blocked.reload.status }, "a bigger plan lifts the limit at once"
  end

  test "at the limit a new client's first visit, first invoice and a draft paid on the spot wait; payments on sent invoices never do" do
    served(10)
    newcomer = client("Ana Diaz")
    job = as_business(@business) { Job.create!(client: newcomer, title: "Mowing") }
    get admin_job_path(job)
    assert_select "#client-limit-notice.banner-danger"
    get new_admin_job_visit_path(job)
    assert_redirected_to admin_job_path(job)
    post admin_job_visits_path(job), params: { visit: { scheduled_on: (@business.today + 1).iso8601, timing: "anytime" } }
    assert_redirected_to admin_job_path(job)
    assert_match "New clients can wait until", flash[:alert]
    assert_equal 0, as_business(@business) { job.visits.count }

    invoice = draft_invoice(newcomer)
    get new_admin_invoice_send_path(invoice)
    assert_select "#client-limit-notice.banner-danger"
    assert_select "form[action=?]", admin_invoice_send_path(invoice), 0
    post admin_invoice_send_path(invoice), params: { channel: "link" }
    assert_redirected_to new_admin_invoice_send_path(invoice)
    assert_equal "draft", as_business(@business) { invoice.reload.status }

    # Paid on the spot would send the draft and serve the client: it waits too (review MF2).
    get new_admin_invoice_payment_path(invoice)
    assert_redirected_to edit_admin_invoice_path(invoice)
    pay(invoice)
    assert_match "New clients can wait until", flash[:alert]
    assert_equal [ "draft", 10 ], [ as_business(@business) { invoice.reload.status }, used ]

    # An invoice already sent (before the limit) always takes payments.
    sent = draft_invoice(client("Old Client")).tap { |i| as_business(@business) { i.mark_sent!(by: @owner, channel: "link") } }
    as_business(@business) { UsageEvent.where(subject: sent).update_all(occurred_at: 2.months.ago) } # served last period, not this one
    pay(sent, amount: "40")
    assert_equal "partially_paid", as_business(@business) { sent.reload.status }

    # Upgraded mid-period: everything goes; the meter keeps the real count.
    @business.update!(plan: plans(:pro))
    pay(invoice)
    assert_equal "paid", as_business(@business) { invoice.reload.status }
    @business.update!(plan: plans(:free))
    assert_equal 11, used, "the real count, over the limit"
    get new_admin_job_visit_path(job)
    assert_response :success, "a client already served books visits again"
  end

  test "requests always come in, and clients still open, approve and pay over the limit" do
    quote = served(11).last
    link = as_business(@business) { quote.client_link! }
    sign_out :user
    get client_link_path(link.token)
    assert_response :success
    post approve_client_quote_path(link.token), params: { version: quote.lock_version, quote_response: { signer_name: quote.client.display_name, terms_accepted: "1" } }
    assert_equal "approved", as_business(@business) { quote.reload.status }
    @business.update!(request_form_enabled: true)
    get public_request_path(@business.handle)
    assert_response :success
    assert_select "form"
  end

  test "the team size shows an upgrade prompt, not the invite form; members stay" do
    as_business(@business) { Invitation.create!(email: "new@example.com", role: "technician", invited_by: @owner) }
    get admin_team_path
    assert_select "#team-limit", /Free plan includes 2 people, counting you and pending invitations\..*Revoking an invitation that hasn't been accepted frees a place/m
    assert_select "a#team-limit-plans[href=?]", admin_plan_path(anchor: "compare-plans"), "See bigger plans"
    assert_select "form[action=?]", admin_invitations_path, 0
  end

  test "a downgrade turns features off but deletes nothing" do
    @business.update!(plan: plans(:pro))
    assert_not Branding.new(@business).show_powered_by?
    quotes = served(12)
    @business.update!(plan: plans(:free))
    assert Branding.new(@business.reload).show_powered_by?
    assert_equal 12, as_business(@business) { Quote.where(id: quotes.map(&:id)).count }
    assert_equal :blocked, @business.entitlements.client_serving
  end

  test "admins at the limit are told to ask; technicians never see the notice" do
    served(11)
    admin = member_with_role("admin", business: @business)
    sign_out :user
    sign_in admin
    post switch_admin_business_path, params: { business: @business.uid }
    get edit_admin_quote_path(draft(client("Ana Diaz")))
    assert_select "#client-limit-notice", /served 11 clients this period; your Free plan includes 10\..*Ask John about a bigger plan/m
    sign_out :user
    tech = member_with_role("technician", business: @business)
    sign_in tech
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_my_day_path
    assert_select "#client-limit-notice", 0
  end

  test "a limit of 0 allows no sends; two first sends at the boundary can't both get the last place" do
    @business.update!(plan_overrides: { "limits" => { "clients_served" => 0 } })
    quote = draft
    get new_admin_quote_send_path(quote)
    assert_select "#client-limit-notice", /doesn't include serving clients/
    post admin_quote_send_path(quote), params: { channel: "link" }
    assert_equal "draft", as_business(@business) { quote.reload.status }

    @business.update!(plan_overrides: {})
    served(9)
    first, second = draft(client("Ana Diaz")), draft(client("Ben Ode"))
    post admin_quote_send_path(first), params: { channel: "link" }
    # Only the page's check is skipped, for this one request; the callback chain is untouched.
    Admin::QuoteSendsController.class_eval { alias_method :original_require_quote_allowance, :require_quote_allowance; define_method(:require_quote_allowance) { nil } }
    begin
      post admin_quote_send_path(second), params: { channel: "link" }
    ensure
      Admin::QuoteSendsController.class_eval { alias_method :require_quote_allowance, :original_require_quote_allowance; remove_method :original_require_quote_allowance }
    end
    assert_match "you've reached it", flash[:alert]
    assert_equal [ "sent", "draft" ], as_business(@business) { [ first.reload.status, second.reload.status ] }
  end

  test "the re-check under the lock refuses visits, invoice sends and paid-on-the-spot drafts that passed the page's check" do
    served(9)
    racer = client("Racer One")
    post admin_quote_send_path(draft(racer)), params: { channel: "link" } # the 10th place goes
    late = client("Late Comer")
    job = as_business(@business) { Job.create!(client: late, title: "Mowing") }
    skipping_page_check(Admin::VisitsController, :require_client_allowance) do
      post admin_job_visits_path(job), params: { visit: { scheduled_on: (@business.today + 1).iso8601, timing: "anytime" } }
    end
    assert_match "you've reached it", flash[:alert]
    assert_equal 0, as_business(@business) { job.visits.count }

    invoice = draft_invoice(late)
    skipping_page_check(Admin::InvoiceSendsController, :require_client_allowance) do
      post admin_invoice_send_path(invoice), params: { channel: "link" }
      assert_match "you've reached it", flash[:alert]
      post admin_invoice_send_path(invoice), params: { invoice_send: { to: "late-comer@example.com", subject: "Your invoice", message: "Thanks" } }
      assert_match "you've reached it", flash[:alert]
    end
    skipping_page_check(Admin::InvoicePaymentsController, :require_client_allowance) { pay(invoice) }
    assert_match "you've reached it", flash[:alert]
    assert_equal [ "draft", 10 ], [ as_business(@business) { invoice.reload.status }, used ]
  end

  # Owner, 2026-12-09 (review SF3): follow-on work never waits; it still counts the client.
  test "follow-on work goes through at the limit for a client not served this month, and counts them" do
    ana = client("Ana Diaz")
    quote, booked, visit = as_business(@business) do
      quote = draft(ana).tap { _1.mark_sent!(by: @owner, channel: "link") }
      booked = Job.create!(client: ana, title: "Edging")
      visit = booked.visits.build(scheduled_on: @business.today + 40, timing: "anytime").tap { _1.schedule!(by: @owner) }
      [ quote, booked, visit ]
    end
    as_business(@business) { visit.reload.cancel!(by: @owner, reason: "Rain", notify_client: false) }
    travel 1.month # a new period: Ana isn't served in it
    served(10)
    assert_equal :blocked, as_business(@business) { Entitlements.for(@business).client_serving }

    # A job from her approved quote: its booking goes through.
    from_quote = as_business(@business) { Job.create!(client: ana, title: "Mowing").tap { _1.update_columns(quote_id: quote.id) } }
    get admin_job_path(from_quote)
    assert_select "#client-limit-notice", 0
    post admin_job_visits_path(from_quote), params: { visit: { scheduled_on: (@business.today + 1).iso8601, timing: "anytime" } }
    assert_equal 1, as_business(@business) { from_quote.visits.count }
    assert_equal 11, used, "it still counts her this month"

    # More on a job already booked: another visit, or the cancelled one put back.
    post admin_job_visits_path(booked), params: { visit: { scheduled_on: (@business.today + 2).iso8601, timing: "anytime" } }
    patch restore_admin_job_visit_path(booked, visit)
    assert_equal [ 2, "scheduled" ], as_business(@business) { [ booked.visits.where.not(status: "cancelled").count, visit.reload.status ] }

    # Invoicing a job, or a quote: sent, or paid on the spot.
    ties = { job: ->(i) { i.update_columns(job_id: as_business(@business) { Job.create!(client: i.client, title: "Work").id }) },
             quote: ->(i) { i.update_columns(quote_id: draft(i.client).id) } }
    ties.each do |kind, tie|
      invoice = draft_invoice(client("Ben #{kind}")).tap(&tie)
      get new_admin_invoice_send_path(invoice)
      assert_select "#client-limit-notice", 0, kind
      post admin_invoice_send_path(invoice), params: { channel: "link" }
      assert_equal "sent", as_business(@business) { invoice.reload.status }, kind
      paid = draft_invoice(client("Cy #{kind}")).tap(&tie)
      pay(paid)
      assert_equal "paid", as_business(@business) { paid.reload.status }, kind
    end
  end

  test "new work still waits: a quote's first send, a new job's first booking, an invoice tied to no job or quote" do
    served(10)
    dee = client("Dee Lane")
    assert Entitlements.new_work?(draft(dee))
    job = as_business(@business) { Job.create!(client: dee, title: "Mowing") }
    assert as_business(@business) { Entitlements.new_work?(job) }
    assert as_business(@business) { Entitlements.new_work?(draft_invoice(dee)) }
    assert_not as_business(@business) { @business.entitlements.allows?(job) }
    assert_raises(ArgumentError) { Entitlements.new_work?(dee) }
  end

  test "the warning from 80% stays; an unlimited plan never sees a notice or a refusal" do
    served(7)
    get admin_root_path
    assert_select "#client-limit-notice", 0, "70% is below the warning"
    served(1)
    get admin_root_path
    assert_select "#client-limit-notice.banner-warning", /served 8 of the 10 clients/

    @business.update!(plan_overrides: { "limits" => { "clients_served" => 2 } })
    as_business(@business) { UsageEvent.delete_all }
    get admin_root_path
    assert_select "#client-limit-notice", 0, "nobody served of 2"
    served(1)
    get admin_root_path
    assert_select "#client-limit-notice.banner-warning", /You can serve 1 more before your count resets/, "a small limit still warns with one left"
    @business.update!(plan_overrides: { "limits" => { "clients_served" => 1 } })
    as_business(@business) { UsageEvent.delete_all }
    get admin_root_path
    assert_select "#client-limit-notice.banner-warning", /Your Free plan includes 1 client this period. You can serve 1 before your count resets/

    @business.update!(plan_overrides: { "limits" => { "clients_served" => nil } })
    served(12)
    quote = draft(client("Ana Diaz"))
    get new_admin_quote_send_path(quote)
    assert_select "#client-limit-notice", 0
    post admin_quote_send_path(quote), params: { channel: "link" }
    assert_equal "sent", as_business(@business) { quote.reload.status }
  end

  test "clients served are counted per business" do
    served(3)
    other = businesses(:two)
    assert_equal [ 3, 0 ], [ used, Entitlements.for(other).used(:clients_served) ]
    assert_not as_business(other) { UsageEvent.exists? }, "another business never sees them"
  end
end
