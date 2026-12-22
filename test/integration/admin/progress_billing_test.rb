require "test_helper"

# PAY-08: progress invoices from a job or a quote before the work is done,
# credited on the final bill; roles and tenancy.
class Admin::ProgressBillingTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(auto_create_jobs: false)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      quote = Quote.start(client:, created_by: users(:one))
      quote.title = "Roof"
      quote.sync_line_items([ { "key" => "r", "name" => "Roof", "quantity" => "1", "unit_price" => "1000" } ])
      quote.save!
      quote.update_columns(status: "approved")
      quote
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  # Under way (PAY-07: before that, a quote's work is billed up front with Take a deposit).
  def make = as_business(@business) { Job.from_quote!(@quote.reload, picks: { @quote.line_items.sole.id => "1" }).tap { _1.update_columns(status: "in_progress") } }

  test "a progress invoice from an open job, lowered, then credited on the job's final invoice" do
    job = make
    post admin_job_invoices_path(job, progress: 1)
    invoice = as_business(@business) { Invoice.last }
    assert_redirected_to edit_admin_invoice_path(invoice)
    assert_equal "Progress invoice #{invoice.number} started from job #{job.number}.", flash[:notice]
    assert_equal [ "progress", 1000_00 ], [ invoice.kind, invoice.total_cents ]

    line = as_business(@business) { invoice.line_items.sole }
    patch admin_invoice_path(invoice), params: { invoice: { lines_present: "1", lines: { "0" => { key: line.key, name: "Roof", quantity: "1", unit_price: "1200" } } } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_match "Roof: only $1,000.00 is left to bill.", response.body

    as_business(@business) do
      invoice.reload.line_items.sole.update!(unit_price: "400")
      invoice.reload.save!
      invoice.mark_sent!(by: users(:one), channel: "link")
      job.reload.complete!(by: users(:one))
    end
    post admin_job_invoices_path(job)
    final = as_business(@business) { Invoice.last }
    assert_equal [ "work", 600_00 ], [ final.kind, final.total_cents ]
  end

  test "a quote's progress invoice bills what isn't done; with nothing left it's refused, saying why" do
    post admin_quote_invoices_path(@quote, progress: 1)
    invoice = as_business(@business) { Invoice.last }
    assert_equal [ "progress", @quote.id, 1000_00 ], [ invoice.kind, invoice.quote_id, invoice.total_cents ]
    post admin_quote_invoices_path(@quote, progress: 1)
    assert_redirected_to admin_quote_path(@quote)
    assert_equal "Couldn't start an invoice: Nothing on #{@quote.number} is left to bill as progress.", flash[:alert]
  end

  test "technicians can't bill progress" do
    job = make
    assert_permission_matrix(owner: true, admin: true, technician: false) { post admin_job_invoices_path(job, progress: 1) }
    assert_permission_matrix(technician: false) { post admin_quote_invoices_path(@quote, progress: 1) }
  end

  test "another business's jobs and quotes aren't found for progress billing" do
    theirs = as_business(businesses(:two)) do
      client = Client.create!(display_name: "Zed", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ])
      Job.create!(client:, title: "Theirs")
    end
    assert_not_found_across_businesses { post admin_job_invoices_path(theirs, progress: 1) }
    their_quote = as_business(businesses(:two)) { Quote.create!(client: theirs.client, title: "Theirs") }
    assert_not_found_across_businesses { post admin_quote_invoices_path(their_quote, progress: 1) }
  end

  test "the pages: progress buttons before the work is done; credits and the share on the invoice; progress, with tax" do
    as_business(@business) { @quote.update_columns(discount_kind: "amount", discount_amount_cents: 100_00, tax_rates: [ { "name" => "State", "percent" => "10" } ]) }
    get admin_quote_path(@quote)
    assert_select "button#quote-progress-invoice.btn-secondary", /Create progress invoice/ # #506: visible, Secondary
    assert_select "#quote-progress-invoice-dialog form[action=?]", admin_quote_invoices_path(@quote, progress: 1) do
      assert_select "input#quote-progress-invoice-percent[name=percent][value=?][required]", "" # #645: no 100% default
      assert_select "input[name=discount]", 0 # the draft asks (PAY-08)
    end
    job = make
    get admin_job_path(job)
    assert_select "button#job-progress-invoice", /Create progress invoice/
    assert_select "#job-progress-invoice-dialog form[action=?]", admin_job_invoices_path(job, progress: 1) do
      assert_select "label", /Quote discount not applied yet: \$100\.00\. Apply now/
      assert_select "button[data-action=\"fill#fill\"]", "Apply all"
    end

    early = as_business(@business) do
      WorkBilling.bill_progress!(job, by: users(:one)).tap do |invoice|
        assert_equal [ 900_00, 990_00 ], [ invoice.subtotal_cents, invoice.total_cents ], "at most what's left after the discount's share (owner, 2026-11-23)"
        invoice.mark_sent!(by: users(:one), channel: "link")
      end
    end
    get admin_invoice_path(early)
    assert_select "#invoice-progress", /Progress invoice/
    as_business(@business) { job.reload.complete!(by: users(:one)) }
    get admin_job_path(job)
    assert_select "#job-progress-invoice", count: 0, text: nil
    assert_select "#job-progress", /Progress billed\s*\$990\.00/

    post admin_job_invoices_path(job)
    final = as_business(@business) { Invoice.last }
    get edit_admin_invoice_path(final)
    assert_select "#quote_totals .quote-totals-credit", /Billed earlier on #{early.number}\s*−\$900\.00/
    assert_select "#quote_totals", /Quote discount\s*−\$100\.00/
    assert_equal 0, final.total_cents
    as_business(@business) { final.reload.mark_sent!(by: users(:one), channel: "link") }

    get admin_quote_path(@quote)
    assert_select "#quote-progress", /Credited on final invoices\s*\$990\.00/
    assert_select "#quote-progress", text: /Over-billed/, count: 0
    assert_select "#quote-progress-invoice", count: 0
    get admin_invoice_path(early)
    assert_select "#invoice-credited", /credited on #{final.number}/
    assert_select "#invoice-void", count: 0

    get client_link_path(as_business(@business) { final.client_link! }.token)
    assert_select ".quote-doc-totals", /Credit from #{early.number} \(billed earlier; \$990\.00 of it still due\)\s*−\$990\.00/, "with the tax the client paid (owner, 2026-11-23)"
    assert_select ".quote-doc-totals", text: /Billed earlier/, count: 0
    get client_link_path(as_business(@business) { early.client_link! }.token)
    assert_select ".quote-doc-kicker", "Progress invoice #{early.number}"
  end

  test "the client's Credit from rows are what each progress invoice charged, with taxed and untaxed work mixed" do
    quote = as_business(@business) do
      @quote.update_columns(tax_rates: [ { "name" => "State", "percent" => "10" } ])
      @quote.line_items.build(key: "g", name: "Gutters", quantity: 1, taxable: false, position: 1).tap { _1.unit_price = "500" }.save!
      @quote.reload
    end
    job = as_business(@business) { Job.from_quote!(quote, picks: quote.line_items.to_h { [ _1.id, "1" ] }) }
    numbers = %w[Roof Gutters].map do |name|
      as_business(@business) do
        invoice = WorkBilling.bill_progress!(job.reload, by: users(:one))
        invoice.line_items.each { _1.name == name ? _1.assign_attributes(quantity: 1, unit_price: "500") : _1.mark_for_destruction }
        invoice.save!
        invoice.mark_sent!(by: users(:one), channel: "link")
        invoice.number
      end
    end
    as_business(@business) { job.reload.complete!(by: users(:one)) }
    post admin_job_invoices_path(job)
    final = as_business(@business) { Invoice.last.tap { _1.mark_sent!(by: users(:one), channel: "link") } }
    get client_link_path(as_business(@business) { final.client_link! }.token)
    assert_select ".quote-doc-totals", /Credit from #{numbers.first} \(billed earlier; \$550\.00 of it still due\)\s*−\$550\.00/, "the roof's $500 with its 10%"
    assert_select ".quote-doc-totals", /Credit from #{numbers.last} \(billed earlier; \$500\.00 of it still due\)\s*−\$500\.00/, "the gutters, untaxed"
  end

  test "the quote and job pages don't query once per progress invoice" do
    job = make
    count = lambda do |path|
      get path # warms up
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get path }
      assert_response :success
      queries
    end
    bill = lambda do
      as_business(@business) do
        invoice = WorkBilling.bill_progress!(job.reload, by: users(:one))
        invoice.line_items.sole.update!(unit_price: "10")
        invoice.reload.save!
        invoice.mark_sent!(by: users(:one), channel: "link")
      end
    end
    2.times { bill.() }
    few = [ admin_quote_path(@quote), admin_job_path(job) ].map { count.(_1) }
    10.times { bill.() }
    many = [ admin_quote_path(@quote), admin_job_path(job) ].map { count.(_1) }
    puts "queries #{few} -> #{many}" if ENV["SHOW_QUERIES"]
    few.zip(many).each { |before, after| assert_operator after - before, :<=, 2, "#{before} queries with 2 progress invoices, #{after} with 12" }
  end

  test "the quote's discount: chosen when creating, changed on the draft, Apply all, and the minimum explained" do
    as_business(@business) do
      @quote.line_items.build(key: "g", name: "Gutters", quantity: 1, position: 1).tap { _1.unit_price = "100" }.save!
      @quote.update_columns(discount_kind: "amount", discount_amount_cents: 300_00)
    end
    roof, gutters = as_business(@business) { @quote.reload.line_items.map { |line| Job.from_quote!(@quote.reload, picks: { line.id => "1" }) } }
    as_business(@business) { roof.reload.complete!(by: users(:one)) }
    post admin_job_invoices_path(roof, discount: "250")
    invoice = as_business(@business) { Invoice.last }
    assert_equal 250_00, invoice.quote_discount_share_cents
    get edit_admin_invoice_path(invoice)
    assert_select "#quote_discount_field label", "Quote discount to apply now"
    assert_select "#quote_discount_remaining", /Remaining unapplied quote discount: \$50\.00/
    assert_select "#invoice_quote_discount_applied[value=?]", "250.00"
    assert_select "#quote_discount_field .input-group:has(#invoice_quote_discount_applied) > .input-addon", "$" # PLT-25

    patch admin_invoice_path(invoice), params: { invoice: { quote_discount_applied: "0" } }, as: :turbo_stream
    assert_equal 200_00, invoice.reload.quote_discount_share_cents, "held to the minimum"
    assert_match "At least $200.00 now: the work left after this invoice can take only $100.00.", response.body
    patch admin_invoice_path(invoice), params: { invoice: { quote_discount_applied: "all" } }
    assert_equal 300_00, invoice.reload.quote_discount_share_cents
    patch admin_invoice_path(invoice), params: { invoice: { quote_discount_applied: "4,000" } }, as: :turbo_stream
    assert_match "$4,000.00 was held to the most this invoice can take, $300.00.", response.body
    patch admin_invoice_path(invoice), params: { invoice: { quote_discount_applied: "40,00" } }, as: :turbo_stream
    assert_match "Quote discount: “40,00” isn&#39;t an amount. Type dollars and cents, like 1,250.00.", response.body
    assert_select "turbo-stream[target=quote_discount_remaining]", 0, "#493: a refused save doesn't redraw it"
    assert_equal 300_00, invoice.reload.quote_discount_share_cents, "refused, not guessed at"
    assert gutters
  end

  # PLT-25 (owner, 2026-12-19): the field stays, so "Apply later" is always there, and nothing says
  # "not applied yet" beside the totals' "Quote discount": what's left unapplied shows under it.
  test "the quote's discount field stays when the draft applies all of it, with what's left unapplied under it" do
    as_business(@business) do
      @quote.line_items.build(key: "g", name: "Gutters", quantity: 1, position: 1).tap { _1.unit_price = "100" }.save!
      @quote.update_columns(discount_kind: "amount", discount_amount_cents: 300_00)
    end
    roof, gutters = as_business(@business) { @quote.reload.line_items.map { |line| Job.from_quote!(@quote.reload, picks: { line.id => "1" }) } }
    as_business(@business) { roof.reload.complete!(by: users(:one)) }
    post admin_job_invoices_path(roof, discount: "all")
    first = as_business(@business) { Invoice.last }
    get edit_admin_invoice_path(first)
    assert_select "#quote_discount_field:not([hidden]) input#invoice_quote_discount_applied[value='300.00'][aria-describedby='quote_discount_remaining quote_discount_hint']"
    assert_select "#quote_discount_field", text: /not applied yet/, count: 0
    assert_select "#quote_discount_remaining", "Remaining unapplied quote discount: $0.00"
    assert_select "#quote_totals", /Quote discount/

    patch admin_invoice_path(first), params: { invoice: { quote_discount_applied: "250" } }, as: :turbo_stream
    assert_select "turbo-stream[target=quote_discount_remaining] template", /Remaining unapplied quote discount: \$50\.00/
    assert_select "turbo-stream[target=invoice_quote_discount_applied]", 0, "the field itself is never redrawn"
    patch admin_invoice_path(first), params: { invoice: { quote_discount_applied: "all" } }, as: :turbo_stream
    assert_select "turbo-stream[target=quote_discount_remaining] template", /Remaining unapplied quote discount: \$0\.00/

    as_business(@business) do
      first.reload.update!(quote_discount_applied: "200")
      first.mark_sent!(by: users(:one), channel: "link")
      gutters.reload.complete!(by: users(:one))
    end
    post admin_job_invoices_path(gutters)
    get edit_admin_invoice_path(as_business(@business) { Invoice.last })
    assert_select "#invoice_quote_discount_applied[value='100.00']"
    assert_select "#quote_discount_remaining", "Remaining unapplied quote discount: $0.00"
  end

  test "a shortfall's discount the last invoice can't take: owed to the client on the quote page and that invoice, with no progress rows" do
    as_business(@business) do
      @quote.line_items.build(key: "s", name: "Stumps", quantity: 3, position: 1).tap { _1.unit_price = "100" }.save!
      @quote.update_columns(discount_kind: "amount", discount_amount_cents: 130_00)
    end
    roof, stumps = as_business(@business) { @quote.reload.line_items.map { |line| Job.from_quote!(@quote.reload, picks: { line.id => line.quantity.to_s }) } }
    as_business(@business) do
      roof.reload.complete!(by: users(:one))
      Invoice.from_job!(roof.reload, by: users(:one)).mark_sent!(by: users(:one), channel: "link")
      stumps.reload.complete!(by: users(:one), done: { stumps.line_items.sole.id => "0" })
      Invoice.from_job!(stumps.reload, by: users(:one)).mark_sent!(by: users(:one), channel: "link")
    end
    last = as_business(@business) { Invoice.order(:id).last }
    get admin_quote_path(@quote)
    assert_select "#quote-progress-owed", /Owed to the client\s*\$100\.00\s*Void all their invoices for this work, newest first, and bill it again\./
    assert_select "#quote-progress", text: /Progress billed|Over-billed|next invoice/, count: 0
    get admin_invoice_path(last)
    assert_select "#invoice-owed", "$100.00 is owed to the client on #{@quote.number}. Void all their invoices for this work, newest first, and bill it again."
  end

  # PLT-25: what's owed back isn't also "remaining" for a later invoice that doesn't exist.
  test "on the last invoice's draft, what's owed to the client isn't counted as remaining" do
    as_business(@business) do
      @quote.line_items.build(key: "s", name: "Stumps", quantity: 3, position: 1).tap { _1.unit_price = "100" }.save!
      @quote.update_columns(discount_kind: "amount", discount_amount_cents: 130_00)
    end
    roof, stumps = as_business(@business) { @quote.reload.line_items.map { |line| Job.from_quote!(@quote.reload, picks: { line.id => line.quantity.to_s }) } }
    last = as_business(@business) do
      roof.reload.complete!(by: users(:one))
      Invoice.from_job!(roof.reload, by: users(:one)).mark_sent!(by: users(:one), channel: "link")
      stumps.reload.complete!(by: users(:one), done: { stumps.line_items.sole.id => "0" })
      Invoice.from_job!(stumps.reload, by: users(:one))
    end
    get edit_admin_invoice_path(last)
    assert_select "#quote_discount_hint", /\$100\.00 more of the quote's discount doesn't fit on this invoice: it's owed to the client/
    assert_select "#quote_discount_remaining", "Remaining unapplied quote discount: $0.00"
  end

  test "B11: with the work left needed for the quote's discount, progress isn't offered, and the page says why" do
    as_business(@business) do
      @quote.line_items.build(key: "s", name: "Steps", quantity: 1, position: 1).tap { _1.unit_price = "100" }.save!
      @quote.update_columns(discount_kind: "amount", discount_amount_cents: 300_00)
    end
    roof, steps = as_business(@business) { @quote.reload.line_items.map { |line| Job.from_quote!(@quote.reload, picks: { line.id => "1" }) } }
    as_business(@business) { roof.reload.complete!(by: users(:one)) }
    post admin_job_invoices_path(roof)
    as_business(@business) { Invoice.last.mark_sent!(by: users(:one), channel: "link") }
    reason = "Nothing is left to bill as progress: the work left is needed for the quote's discount."
    get admin_job_path(steps)
    assert_select "#job-progress-invoice", 0
    assert_select "#job-progress-blocked", reason
    get admin_quote_path(@quote)
    assert_select "#quote-progress-invoice", 0
    assert_select "#quote-progress-blocked", reason
    post admin_job_invoices_path(steps, progress: 1)
    assert_equal "Couldn't start an invoice: #{reason}", flash[:alert]
  end

  test "Create progress invoice isn't offered once a progress draft already bills everything left" do
    job = make
    get admin_job_path(job)
    assert_select "#job-progress-invoice"
    post admin_job_invoices_path(job, progress: 1) # a draft for all of it
    get admin_job_path(job)
    assert_select "#job-progress-invoice", 0
    get admin_quote_path(@quote)
    assert_select "#quote-progress-invoice", 0
  end

  test "#504: a progress invoice offers no way to add items, and a custom line sent anyway is refused" do
    job = make
    post admin_job_invoices_path(job, progress: 1)
    invoice = as_business(@business) { Invoice.last }
    get edit_admin_invoice_path(invoice)
    assert_select "button[data-action='quote-builder#addCustom']", 0
    assert_select "[data-controller~=catalog-picker]", 0
    assert_select "p", /A progress invoice only bills the work, so items can't be added here/

    line = as_business(@business) { invoice.line_items.sole }
    patch admin_invoice_path(invoice), params: { invoice: { lines_present: "1", lines: { "0" => { key: line.key, name: "Roof", quantity: "1", unit_price: "500" },
                                                                                         "1" => { key: "extra", name: "Dump fee", quantity: "1", unit_price: "300" } } } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_match "Dump fee isn&#39;t part of the job. A progress invoice only bills the work, so take it off.", response.body
    assert_equal [ [ "Roof", 1000_00 ] ], as_business(@business) { invoice.reload.line_items.map { [ _1.name, _1.unit_price_cents ] } }

    get edit_admin_invoice_path(as_business(@business) { Invoice.create!(client: invoice.client, kind: "work") })
    assert_select "button[data-action='quote-builder#addCustom']", 1, "other invoices still take custom lines"
  end

  test "#504: Edit items on the job won't remove a line billed as progress, and says what to do" do
    job = make
    post admin_job_invoices_path(job, progress: 1)
    invoice = as_business(@business) { Invoice.last.tap { _1.mark_sent!(by: users(:one), channel: "link") } }
    roof = as_business(@business) { job.line_items.sole }
    patch admin_job_path(job), params: { job: { lock_version: as_business(@business) { job.reload.lock_version }, line_items_attributes: { "0" => { id: roof.id, _destroy: "1" } } } }
    assert_response :unprocessable_content
    assert_match "Roof is billed on #{invoice.number}. Void the invoice first to remove it.", response.body
    assert_equal [ "Roof" ], as_business(@business) { job.reload.line_items.map(&:name) }

    patch admin_job_path(job), params: { job: { lock_version: as_business(@business) { job.reload.lock_version },
                                                line_items_attributes: { "0" => { id: roof.id, name: "Roof", quantity: "1", unit_price: "900" } } } }
    assert_response :unprocessable_content
    assert_match "Roof is billed on #{invoice.number} for $1,000.00 of progress, more than it would now be worth. Void the invoice first to lower it.", response.body
    assert_equal 1000_00, as_business(@business) { roof.reload.unit_price_cents }
  end

  test "#506: Bill N% of what's left starts each line at that share; a percent that isn't one is refused" do
    job = make
    get admin_job_path(job)
    assert_select "#job-progress-invoice-dialog input#job-progress-invoice-percent[name=percent][value=?][required][placeholder=?]", "", "30" # #645: no 100% default
    post admin_job_invoices_path(job, progress: 1, percent: "")
    assert_equal "Couldn't start an invoice: Type how much of what's left to bill, like 30.", flash[:alert]
    post admin_job_invoices_path(job, progress: 1, percent: "30%")
    invoice = as_business(@business) { Invoice.last }
    assert_equal [ [ 0.3.to_d, 1000_00 ] ], as_business(@business) { invoice.line_items.map { [ _1.quantity, _1.unit_price_cents ] } }
    assert_equal 300_00, invoice.total_cents
    assert_not as_business(@business) { invoice.upfront }, "the job is under way: a progress invoice"
    as_business(@business) { invoice.mark_sent!(by: users(:one), channel: "link") }

    post admin_job_invoices_path(job, progress: 1, percent: "50") # half of the $700 left
    assert_equal 350_00, as_business(@business) { Invoice.last.total_cents }
    %w[0 101 abc 1e2].each do |bad|
      post admin_job_invoices_path(job, progress: 1, percent: bad)
      assert_equal "Couldn't start an invoice: Bill from 1% to 100% of what's left, like 30.", flash[:alert], bad
    end
    post admin_quote_invoices_path(@quote, progress: 1, percent: "200")
    assert_equal "Couldn't start an invoice: Bill from 1% to 100% of what's left, like 30.", flash[:alert]
  end

  # #645 (Rapid Rooter): a job without a quote billed before any work is done.
  test "#645: progress billed before any work is a deposit to the client, due on receipt" do
    job = as_business(@business) do
      Job.create!(client: @quote.client, title: "Water heater", line_items_attributes: [ { name: "Water heater", quantity: 1, unit_price: "2070" } ])
    end
    post admin_job_invoices_path(job, progress: 1, percent: "50")
    invoice = as_business(@business) { Invoice.last }
    assert_equal [ true, "Deposit invoice", "due_on_receipt", 1035_00 ], as_business(@business) { [ invoice.upfront, invoice.kind_label, invoice.payment_terms, invoice.total_cents ] }
    assert_equal as_business(@business) { @business.today }, invoice.due_on
    as_business(@business) { invoice.mark_sent!(by: users(:one), channel: "link") }
    get admin_invoice_path(invoice)
    assert_select "#invoice-progress", /billed before any work was done, so your client sees it as a deposit/
    get client_link_path(as_business(@business) { invoice.client_link! }.token)
    assert_select ".quote-doc-kicker", "Deposit invoice #{invoice.number}"
    assert_select "#invoice-deposit-note", /A deposit before the work starts/
    assert_match(/\ADeposit invoice #{invoice.number} from/, as_business(@business) { InvoiceMailer.default_subject(invoice.reload) })

    as_business(@business) { job.reload.update_columns(status: "in_progress") }
    post admin_job_invoices_path(job, progress: 1, percent: "50")
    assert_equal [ false, "Progress invoice" ], as_business(@business) { Invoice.last.then { [ _1.upfront, _1.kind_label ] } }, "under way: progress"
  end

  test "#506: a progress invoice tells the client how much of the quote is billed (the page and PDF share the document)" do
    as_business(@business) { @quote.update_columns(tax_rates: [ { "name" => "State", "percent" => "10" } ]); @quote.reload.save! }
    job = make
    first = as_business(@business) { WorkBilling.bill_progress!(job, by: users(:one), percent: "30").tap { _1.mark_sent!(by: users(:one), channel: "link") } }
    second = as_business(@business) { WorkBilling.bill_progress!(job.reload, by: users(:one), percent: "50") }
    as_business(@business) { second.reload.mark_sent!(by: users(:one), channel: "link") }
    get client_link_path(as_business(@business) { second.client_link! }.token)
    assert_select "#invoice-progress-summary" do
      assert_select "div", /Quote #{@quote.number} total\s*\$1,100\.00/
      assert_select "div", /Billed before this invoice\s*\$330\.00/
      assert_select "div", /This invoice\s*\$385\.00/
      assert_select "div", /Left to bill\s*\$385\.00/
      assert_select "p", "65% of the quote is billed so far."
    end
    get client_link_path(as_business(@business) { first.client_link! }.token)
    assert_select "#invoice-progress-summary", /Billed before this invoice\s*\$0\.00/
    assert_select "#invoice-discount-share", 0, "no discount on this quote"
  end

  test "#507: a job's Value is what its invoices bill, and progress prices say they include the discount" do
    as_business(@business) do
      @quote.line_items.sole.update!(discount_kind: "amount", discount_amount: "100")
      @quote.update!(discount_kind: "percent", discount_percent: 10)
      @quote.update_columns(tax_rates: [ { "name" => "State", "percent" => "10" } ])
      @quote.reload.save!
    end
    job = make
    get admin_job_path(job)
    assert_select "#job-value", "$891.00" # ($1,000 − $100) × 90% + 10% tax: the quote's total
    assert_select "#job-value + dd", "After the quote's discount"
    assert_equal 891_00, as_business(@business) { @quote.reload.total_cents }
    assert_equal 891_00, as_business(@business) { job.reload.total_cents }, "the jobs list reads the same"

    invoice = as_business(@business) { WorkBilling.bill_progress!(job, by: users(:one)).tap { _1.mark_sent!(by: users(:one), channel: "link") } }
    get client_link_path(as_business(@business) { invoice.client_link! }.token)
    assert_select "#invoice-discount-share", "These prices include your share of the quote's discount."
  end

  test "#505: items above the approved quote are flagged on the job and its invoices, not blocked" do
    job = make
    get admin_job_path(job)
    assert_select "#job-above-quote", 0
    as_business(@business) do
      job.line_items.sole.update!(unit_price: "1200")
      job.line_items.create!(name: "Change order extra", quantity: 1, unit_price: "1000", taxable: true, position: 2)
      job.reload.save!
    end
    get admin_job_path(job)
    # #642 (D2): the added line waits for the client's approval, so only the raised price is above the quote
    assert_select "#job-above-quote", /#{job.number} comes to \$200\.00 more than the client approved on quote #{@quote.number}, before tax\.\s*They haven't approved the extra/
    assert_select "#job-above-quote a[href=?]", admin_help_article_path("change-orders") # QTE-10: ask the client with a change order

    post admin_job_invoices_path(job, progress: 1)
    invoice = as_business(@business) { Invoice.last }
    assert_equal [ 1000_00 ], as_business(@business) { invoice.line_items.map(&:unit_price_cents) }, "the raised price waits for the final invoice (#505); the added line isn't billed (#642)"
    get edit_admin_invoice_path(invoice)
    assert_select "#invoice-above-quote-#{job.uid}", /\$200\.00 more than the client approved/
    get edit_admin_job_path(job, items: 1)
    assert_select "#job-items", 1
    assert_match "A price above the quote&#39;s is billed on the final invoice", response.body
    assert_match "An item the quote doesn&#39;t have isn&#39;t billed until the client approves it in a change order", response.body # #642
  end

  test "#473: a job completed short shows what was done on the quote's Jobs card" do
    as_business(@business) { @quote.line_items.sole.update!(quantity: 10, unit_price: "100", unit: "visit") }
    job = as_business(@business) { Job.from_quote!(@quote.reload, picks: { @quote.line_items.sole.id => "1" }) }
    other = as_business(@business) { Job.from_quote!(@quote.reload, picks: { @quote.line_items.sole.id => "4" }) }
    as_business(@business) { other.reload.complete!(by: users(:one), done: { other.line_items.sole.id => "2" }) }
    get admin_quote_path(@quote)
    assert_select "#quote-progress-lines", /In #{job.number}: 1 \(unscheduled\), #{other.number}: 2 of 4 visits done/ # QTE-11
  end

  # Review of #571: values, the summary, the percent box and the notices at their edges.

  def split_quote(quantity: 3, price: "100", discount: "100", tax: "6.25", line_discount: nil)
    as_business(@business) do
      line = @quote.line_items.sole
      line.update!(quantity:, unit_price: price, **(line_discount ? { discount_kind: "amount", discount_amount: line_discount } : {}))
      @quote.set_discount("amount", discount) if discount
      @quote.tax_rate_list = [ Pricing::TaxRate.new(name: "State", percent: tax) ] if tax
      @quote.save!
      @quote.reload
    end
  end

  test "#507: jobs splitting a quote add up to its total to the cent, discounts and tax shared by largest remainder" do
    split_quote(line_discount: "1")
    jobs = 3.times.map { as_business(@business) { Job.from_quote!(@quote.reload, picks: { @quote.line_items.sole.id => "1" }) } }
    as_business(@business) do
      jobs.each(&:reload)
      assert_equal @quote.reload.total_cents, jobs.sum(&:total_cents), "$300 − $1 − $100 + 6.25% tax, split three ways"
      assert_equal [ 66_33, 66_33, 66_33 ].sum + 1, jobs.sum { _1.totals.subtotal.cents - _1.totals.discount.cents }
      assert_equal jobs.map(&:total_cents), jobs.map { _1.totals.total.cents }, "the cache (lists, Home, export) matches the page"

      jobs.first.reload.cancel!(by: users(:one))
      live = jobs.drop(1).map(&:reload)
      assert_operator live.sum(&:total_cents), :<, @quote.total_cents, "the cancelled job's work is to do again, not in a job"
      assert_equal @quote.total_cents, QuoteValue.new(@quote).total_cents, "the live jobs and the work to do still add up"
    end

    # A line's percent discount is worked out once and shared too: 3 × $10.10 at 5% off, 7% tax.
    quote = as_business(@business) do
      quote = Quote.start(client: @quote.client, created_by: users(:one))
      quote.tax_rate_list = [ Pricing::TaxRate.new(name: "State", percent: "7") ]
      quote.sync_line_items([ { "key" => "p", "name" => "Panels", "quantity" => "3", "unit_price" => "10.10", "discount_kind" => "percent", "discount_value" => "5" } ])
      quote.save!
      quote.tap { _1.update_columns(status: "approved") }
    end
    panels = 3.times.map { as_business(@business) { Job.from_quote!(quote.reload, picks: { quote.line_items.sole.id => "1" }) } }
    as_business(@business) do
      assert_equal 30_79, quote.reload.total_cents
      assert_equal 30_79, panels.sum { _1.reload.total_cents }, "each 5% rounded alone came to $30.78"
      invoice = WorkBilling.bill_progress!(panels.first.reload, by: users(:one), percent: "50").tap { _1.reload.mark_sent!(by: users(:one), channel: "link") }
      assert invoice.reload.progress_summary[:changes].zero?, "no “Changes since the quote −$0.01”"
    end
  end

  test "#507: a title-only save leaves siblings alone; a money change takes the quote's lock and refreshes them; values are read once" do
    split_quote
    first, second = 2.times.map do
      as_business(@business) do
        Job.from_quote!(@quote.reload, picks: { @quote.line_items.sole.id => "1" }).tap do |job|
          assert_equal Job.find(job.id).total_cents, job.total_cents, "from_quote! returns the job with its cached totals refreshed"
        end
      end
    end
    as_business(@business) do
      second.update_columns(total_cents: 1)
      first.reload.update!(title: "Front beds")
      assert_equal 1, second.reload.total_cents, "no money changed: siblings aren't refreshed"
      locks = []
      sub = ->(*, payload) { locks << payload[:sql] if payload[:sql].match?(/FROM "quotes".*FOR UPDATE/m) }
      ActiveSupport::Notifications.subscribed(sub, "sql.active_record") { first.reload.update!(tax_rates: [ { "name" => "State", "percent" => "8" } ]) }
      assert_not_empty locks, "the quote's row is locked before the job's (JOB-09's order)"
      assert_not_equal 1, second.reload.total_cents, "refreshed"
      job = first.reload
      assert_same job.totals, job.totals
    end
  end

  test "#506: the summary takes off a discount staff gave on a work invoice, with its tax" do
    as_business(@business) { @quote.line_items.sole.update!(quantity: 2, unit_price: "500") }
    one, two = 2.times.map { as_business(@business) { Job.from_quote!(@quote.reload, picks: { @quote.line_items.sole.id => "1" }) } }
    as_business(@business) do
      WorkBilling.bill_progress!(two.reload, by: users(:one), percent: "50").reload.mark_sent!(by: users(:one), channel: "link")
      one.reload.complete!(by: users(:one))
      work = Invoice.from_job!(one.reload, by: users(:one))
      work.set_discount("amount", "50")
      work.save!
      work.reload.mark_sent!(by: users(:one), channel: "link")
      last = WorkBilling.bill_progress!(two.reload, by: users(:one)).tap { _1.reload.mark_sent!(by: users(:one), channel: "link") }
      summary = last.reload.progress_summary
      assert_equal [ 50_00, 950_00, 0, 100 ], [ summary[:extra].cents, summary[:total].cents, summary[:left].cents, summary[:percent] ]
    end
  end

  test "#506: N% that comes to $0.00 on every line is refused" do
    as_business(@business) { @quote.line_items.sole.update!(unit_price: "0.01") }
    job = make
    post admin_job_invoices_path(job, progress: 1, percent: "10")
    assert_equal "Couldn't start an invoice: 10% of what's left comes to $0.00. Bill a larger share.", flash[:alert]
    assert_equal 0, as_business(@business) { Invoice.count }
  end

  test "#507: the backfill and the export agree with the job page" do
    split_quote
    jobs = 3.times.map { as_business(@business) { Job.from_quote!(@quote.reload, picks: { @quote.line_items.sole.id => "1" }) } }
    as_business(@business) { Job.where(id: jobs.map(&:id)).update_all(total_cents: 1, tax_cents: 1) } # cached before #507
    assert_equal 1, Job.refresh_all_values!
    assert_equal 1, Job.refresh_all_values!, "idempotent"
    as_business(@business) do
      assert_equal @quote.reload.total_cents, Job.where(id: jobs.map(&:id)).sum(:total_cents)
      csv = CSV.parse(DataExport.table("jobs").generate.first.delete_prefix(DataExport::Table::BOM), headers: true)
      rows = csv.select { _1["From quote"] == @quote.number }
      assert_equal 3, rows.size
      rows.each { |row| assert_equal "State 6.25%: #{row["Tax"]}", row["Taxes"] }
    end
  end

  test "#506: the client's summary uses the sent version of an invoice being revised, and a void invoice has none" do
    job = make
    first = as_business(@business) { WorkBilling.bill_progress!(job, by: users(:one), percent: "30").tap { _1.mark_sent!(by: users(:one), channel: "link") } }
    second = as_business(@business) { WorkBilling.bill_progress!(job.reload, by: users(:one), percent: "50").tap { _1.reload.mark_sent!(by: users(:one), channel: "link") } }
    post revise_admin_invoice_path(first)
    as_business(@business) do
      first.reload.line_items.sole.update!(unit_price: "100")
      first.reload.save!
      assert first.reload.revising?
      assert_equal 300_00, second.reload.progress_summary[:before].cents, "what the client was sent, never an unsent change"
      second.reload.void!(by: users(:one), reason: "Wrong amount")
      assert_nil second.reload.progress_summary
    end
    get client_link_path(as_business(@business) { second.client_link! }.token)
    assert_select "#invoice-progress-summary", 0
  end

  test "#506: the summary counts changes since the quote: a job taxed differently, and work added" do
    job = make
    as_business(@business) { job.update!(tax_rates: [ { "name" => "State", "percent" => "10" } ]) } # the quote has no tax
    invoice = as_business(@business) { WorkBilling.bill_progress!(job.reload, by: users(:one), percent: "50").tap { _1.reload.mark_sent!(by: users(:one), channel: "link") } }
    get client_link_path(as_business(@business) { invoice.client_link! }.token)
    assert_select "#invoice-progress-summary" do
      assert_select "div", /Quote #{@quote.number} total\s*\$1,000\.00/
      assert_select "div", /Changes since the quote\s*\+\$100\.00/
      assert_select "div", /Total for the work\s*\$1,100\.00/
      assert_select "div", /Left to bill\s*\$550\.00/
      assert_select ".quote-totals-total", 0, "a plain row"
      assert_select "p", "50% of the work is billed so far."
    end

    as_business(@business) do # #642 (D2): work added that the quote approved as used
      item = CatalogItem.create!(name: "Extra", unit: "each", unit_price: "500", billed_as_used: true)
      @quote.line_items.create!(key: "extra", name: "Extra", catalog_item: item, billed_as_used: true, quantity: 0, unit_price_cents: 500_00, position: 9)
      job.reload.line_items.create!(name: "Extra", catalog_item: item, quantity: 1, unit_price: "500", taxable: true, position: 5)
      job.reload.save!
    end
    extra = as_business(@business) { WorkBilling.bill_progress!(job.reload, by: users(:one)).tap { _1.reload.mark_sent!(by: users(:one), channel: "link") } }
    get client_link_path(as_business(@business) { extra.client_link! }.token)
    assert_select "#invoice-progress-summary" do
      assert_select "div", /Changes since the quote\s*\+\$650\.00/
      assert_select "div", /Total for the work\s*\$1,650\.00/
      assert_select "div", /Billed before this invoice\s*\$550\.00/
      assert_select "div", /This invoice\s*\$1,100\.00/
      assert_select "div", /Left to bill\s*\$0\.00/
    end
  end

  test "#506: N% keeps each line's quantity, lowering the price to fit a discount held back or progress billed before" do
    as_business(@business) { @quote.line_items.sole.update!(quantity: 10, unit_price: "300"); @quote.set_discount("percent", "10"); @quote.save! }
    job = as_business(@business) { Job.from_quote!(@quote.reload, picks: { @quote.line_items.sole.id => "10" }) }
    post admin_job_invoices_path(job, progress: 1, percent: "30")
    first = as_business(@business) { Invoice.last }
    assert_equal [ [ 3.to_d, 270_00 ] ], as_business(@business) { first.line_items.map { [ _1.quantity, _1.unit_price_cents ] } }, "30% of the $2,700 left after the discount"
    as_business(@business) { first.mark_sent!(by: users(:one), channel: "link") }
    post admin_job_invoices_path(job, progress: 1, percent: "30")
    second = as_business(@business) { Invoice.last }
    assert_equal [ [ 3.to_d, 189_00 ] ], as_business(@business) { second.line_items.map { [ _1.quantity, _1.unit_price_cents ] } }, "30% of the $1,890 left"

    other = as_business(@business) do
      quote = Quote.start(client: @quote.client, created_by: users(:one))
      quote.sync_line_items([ { "key" => "h", "name" => "Hedges", "quantity" => "1.5", "unit_price" => "100" } ])
      quote.save!
      quote.update_columns(status: "approved")
      Job.from_quote!(quote.reload, picks: { quote.line_items.sole.id => "1.5" })
    end
    post admin_job_invoices_path(other, progress: 1, percent: "33.33")
    third = as_business(@business) { Invoice.last }
    line = as_business(@business) { third.line_items.sole }
    assert_equal 0.5.to_d, line.quantity, "1.5 × 33.33%, to four places"
    assert_operator third.total_cents, :<=, 50_00, "never more than 33.33% of $150"
  end

  test "#507: the discount note needs some discount: none once work invoices applied all of the quote's" do
    as_business(@business) do
      @quote.line_items.build(key: "g", name: "Gutters", quantity: 1, position: 1).tap { _1.unit_price = "500" }.save!
      @quote.set_discount("amount", "100")
      @quote.save!
    end
    roof, gutters = as_business(@business) { @quote.reload.line_items.map { |line| Job.from_quote!(@quote.reload, picks: { line.id => "1" }) } }
    early = as_business(@business) { WorkBilling.bill_progress!(gutters, by: users(:one)).tap { _1.reload.mark_sent!(by: users(:one), channel: "link") } }
    as_business(@business) do
      assert early.reload.includes_quote_discount_share?, "the discount is still to come"
      roof.reload.complete!(by: users(:one))
      Invoice.from_job!(roof.reload, by: users(:one), discount: "all").mark_sent!(by: users(:one), channel: "link")
      assert_not early.reload.includes_quote_discount_share?, "the roof's invoice applied all of it"
    end
  end

  test "#506: the percent dialog: first field, a labelled % addon, checked in the browser, and a refused value comes back" do
    job = make
    get admin_job_path(job)
    assert_select "#job-progress-invoice-dialog" do
      assert_select "label[for=job-progress-invoice-percent]", "Bill this much of what's left (%)"
      assert_select ".input-group input#job-progress-invoice-percent[type=number][min='1'][max='100'][required][autofocus]"
      assert_select ".input-group .input-addon[aria-hidden=true]", "%"
    end
    post admin_job_invoices_path(job, progress: 1, percent: "150")
    follow_redirect!
    assert_select "[data-controller=modal][data-modal-open-value=true] #job-progress-invoice-percent[value='150'][aria-invalid=true]"
    assert_select "#job-progress-invoice-dialog .error-text", "Bill from 1% to 100% of what's left, like 30."
    assert_select "#flash .toast", text: /150/, count: 0
  end

  test "#505: once billed, the notice says what was billed" do
    job = make
    as_business(@business) { job.line_items.sole.update!(unit_price: "1200"); job.reload.save! } # a price raised (#642: an added line waits for approval)
    invoice = as_business(@business) { WorkBilling.bill_progress!(job.reload, by: users(:one)).tap { _1.reload.mark_sent!(by: users(:one), channel: "link") } }
    get admin_invoice_path(invoice)
    assert_select "#invoice-above-quote-#{job.uid}", /This invoice bills #{job.number}, which comes to \$200\.00 more than the client approved/
    as_business(@business) { job.reload.complete!(by: users(:one)); Invoice.from_job!(job.reload, by: users(:one)).mark_sent!(by: users(:one), channel: "link") }
    get admin_job_path(job)
    assert_select "#job-above-quote", /#{job.number} is billed for \$200\.00 more than the client approved/
  end
end
