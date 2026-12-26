require "test_helper"

# PAY-07: Take a deposit and Take back from the quote page, how deposits show on staff and client
# pages (quote, invoice, PDF-shared document, email), the export, roles and tenancy.
class Admin::DepositsTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(auto_create_jobs: false)
    @owner = users(:one)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.title = "Deck"
      quote.tax_rate_list = [ Pricing::TaxRate.new(name: "State", percent: 10) ]
      quote.sync_line_items([ { "key" => "d", "name" => "Deck", "quantity" => "1", "unit_price" => "1000" } ])
      quote.save!
      quote.update_columns(status: "approved")
      quote
    end
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def make = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: { @quote.line_items.sole.id => "1" }) }
  def latest = as_business(@business) { Invoice.order(:id).last }
  def send!(invoice) = as_business(@business) { invoice.reload.mark_sent!(by: @owner, channel: "link") && invoice.reload }
  def pay!(invoice) = as_business(@business) { invoice.reload.record_payment!(by: @owner, amount: invoice.reload.balance.to_s, received_on: @business.today, payment_method: "cash") && invoice.reload }

  test "Take a deposit replaces progress billing before the work is under way; progress comes back once it is" do
    job = make
    get admin_quote_path(@quote)
    assert_select "button#quote-take-deposit.btn-secondary", /Take a deposit/
    assert_select "#quote-take-deposit-dialog form[action=?]", admin_quote_deposits_path(@quote) do
      assert_select "input#deposit-amount[name=amount]"
      assert_select "select#deposit-kind[name=deposit_kind] option[value=percent][selected]", /% of the quote's total/
      assert_select ".help", /The quote's total is \$1,100\.00\. At most \$1,100\.00/
    end
    assert_select "#quote-progress-invoice", 0, "billing before any work is done is a deposit"

    as_business(@business) { job.reload.update_columns(status: "in_progress") }
    get admin_quote_path(@quote)
    assert_select "button#quote-progress-invoice", /Create progress invoice/
    assert_select "button#quote-take-deposit.btn-tertiary", /Take a deposit/, "still there for a second deposit"
  end

  test "the job page follows the same rule: Take a deposit before the work is under way, progress after" do
    job = make
    get admin_job_path(job)
    assert_select "#job-progress-invoice", 0
    assert_select "#invoices button#quote-take-deposit", /Take a deposit/
    as_business(@business) { job.reload.update_columns(status: "in_progress") }
    get admin_job_path(job)
    assert_select "button#job-progress-invoice", /Create progress invoice/
    assert_select "#quote-take-deposit", 0
  end

  test "the progress dialog says how much to bill at most once deposits are paid" do
    job = make
    as_business(@business) { job.reload.update_columns(status: "in_progress") }
    get admin_quote_path(@quote)
    assert_select "#quote-progress-invoice-deposit-note", 0, "no deposit paid, no hint"
    pay!(send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "300", by: @owner) }))
    get admin_quote_path(@quote)
    assert_select "#quote-progress-invoice-deposit-note", "Deposits paid: $300.00. Bill at most $800.00 (what's still expected, minus deposits not yet taken off an invoice) or the rest of the deposit will be refunded."
    get admin_job_path(job)
    assert_select "#job-progress-invoice-deposit-note", /Bill at most \$800\.00/
    pay!(send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "800", by: @owner) }))
    get admin_quote_path(@quote)
    assert_select "#quote-progress-invoice-deposit-note", /Deposits paid: \$1,100\.00\. Bill at most \$0\.00/
  end

  test "a refund after applying: the deposit's staff and client pages add up, and the receipt says it's paid" do
    deposit = pay!(send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "300", by: @owner) }))
    post admin_quote_invoices_path(@quote)
    send!(latest)
    payment = as_business(@business) { deposit.reload.payments.sole }
    patch admin_invoice_payment_path(deposit, payment), params: { reason: "Refunded $200", payment: { amount: "100" } }
    assert_redirected_to admin_invoice_path(deposit)
    get admin_invoice_path(deposit)
    assert_select "#payments-total" do
      assert_select "div", /Paid\s*\$100\.00/
      assert_select "#payments-deposit-refunded", /Taken off invoices, then refunded\s*\$200\.00/
      assert_select "div", /Balance\s*\$0\.00/
    end
    get client_link_path(as_business(@business) { deposit.client_link! }.token)
    assert_select ".invoice-doc-balance" do
      assert_select "div", /Paid\s*−\$100\.00/
      assert_select "#invoice-deposit-refunded", /Taken off your invoices, then refunded\s*−\$200\.00/
      assert_select ".quote-totals-total", /Balance due\s*\$0\.00/
    end
    mail = as_business(@business) { PaymentMailer.with(business_id: @business.id, to: "pat@example.com", payment_id: payment.id).receipt.deliver_now }
    assert_includes mail.text_part.body.to_s, "Paid in full", "as the invoice page counts it"

    patch admin_invoice_payment_path(deposit, payment), params: { reason: "Not refunded after all", payment: { amount: "300" } }
    assert_equal 300_00, as_business(@business) { deposit.reload.amount_paid_cents }, "a mistaken refund can be put back"
  end

  test "a part-paid deposit when the last of the work is billed: Stop asking for the rest" do
    deposit = send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "300", by: @owner) })
    as_business(@business) { deposit.reload.record_payment!(by: @owner, amount: "100", received_on: @business.today, payment_method: "cash") }
    patch release_admin_invoice_path(deposit)
    assert_equal "#{@quote.number} still has work to bill: what's paid of #{deposit.number} comes off it.", flash[:alert], "a stale or crafted request"
    post admin_quote_invoices_path(@quote)
    final = latest
    get edit_admin_invoice_path(final)
    assert_select "#invoice-unpaid-deposits", /stop asking for the rest if part of it is paid/ do
      assert_select "form[action=?]", void_admin_invoice_path(deposit), 0, "it has payments, so it can't be voided"
      assert_select "form[action=?] button", release_admin_invoice_path(deposit), "Stop asking for the rest"
    end
    send!(final)
    get admin_invoice_path(deposit)
    assert_select "#payments-deposit-release form[action=?]", release_admin_invoice_path(deposit)
    patch release_admin_invoice_path(deposit), headers: { "HTTP_REFERER" => admin_invoice_url(deposit) }
    assert_redirected_to admin_invoice_url(deposit)
    assert_equal "#{deposit.number} no longer asks for the $200.00 not paid.", flash[:notice]
    assert_equal [ "paid", 0 ], as_business(@business) { [ deposit.reload.status, deposit.balance.cents ] }
    get admin_invoice_path(deposit)
    assert_select "#payments-deposit-released", /No longer asked for\s*\$200\.00/
    assert_select "#payments-deposit-release", 0
    assert_select "li", /Stopped asking for the rest \(\$200\.00\) by/
    get client_link_path(as_business(@business) { deposit.client_link! }.token)
    assert_select "#invoice-deposit-released", /No longer asked for\s*−\$200\.00/
    patch release_admin_invoice_path(deposit)
    assert_equal "#{deposit.number} isn't asking for anything.", flash[:alert]
  end

  test "paying an over-cap draft deposit on the spot says why instead of failing" do
    deposit = as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "1100", by: @owner) }
    as_business(@business) { @quote.reload.drop_work!("d", quantity: nil, note: nil, by: @owner) }
    post admin_invoice_payments_path(deposit), params: { payment: { amount: "1100", received_on: @business.today.iso8601, payment_method: "cash" } }
    assert_redirected_to edit_admin_invoice_path(deposit)
    assert_match "Fix the invoice before recording a payment: Nothing is left to take a deposit for", flash[:alert]
    refute_includes flash[:alert], "..", "one full stop"
    assert_equal [ "draft", 0 ], as_business(@business) { [ deposit.reload.status, deposit.payments.count ] }
  end

  test "a work invoice billing the last of the work warns about an unpaid deposit and offers to void it" do
    deposit = send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "300", by: @owner) })
    post admin_quote_invoices_path(@quote)
    final = latest
    get new_admin_invoice_send_path(final)
    assert_select "#invoice-unpaid-deposits", /bills the last of the work on #{@quote.number}/ do
      assert_select "form[action=?] button", void_admin_invoice_path(deposit), "Void #{deposit.number}"
    end
    get edit_admin_invoice_path(final)
    assert_select "#invoice-unpaid-deposits"
    patch void_admin_invoice_path(deposit), params: { reason: "Not needed: the work is billed in full on #{final.number}" }
    assert_equal "void", as_business(@business) { deposit.reload.status }
    get new_admin_invoice_send_path(final)
    assert_select "#invoice-unpaid-deposits", 0
  end

  test "a percent or a fixed amount makes a draft deposit invoice; too much comes back to the dialog, saying why" do
    post admin_quote_deposits_path(@quote), params: { amount: "30", deposit_kind: "percent" }
    deposit = latest
    assert_redirected_to edit_admin_invoice_path(deposit)
    assert_equal "Deposit invoice #{deposit.number} started for quote #{@quote.number}. Send it when it's ready.", flash[:notice]
    assert_equal [ "deposit", 330_00, 0 ], [ deposit.kind, deposit.total_cents, deposit.tax_cents ]
    assert_equal [ "due_on_receipt", deposit.issued_on ], [ deposit.payment_terms, deposit.due_on ], "#645: whatever the usual terms"

    get edit_admin_invoice_path(deposit)
    assert_select "#invoice-deposit-items", /A deposit has one line, its amount/
    assert_select "#invoice-deposit", /Deposit invoice: money up front/

    post admin_quote_deposits_path(@quote), params: { amount: "800", deposit_kind: "amount" }
    assert_redirected_to admin_quote_path(@quote)
    assert_equal "Couldn't take a deposit: A deposit on #{@quote.number} can be at most $770.00: what's still expected, minus deposits not yet taken off an invoice.", flash[:alert]
    follow_redirect!
    assert_select "[data-controller=modal][data-modal-open-value=true] #quote-take-deposit-dialog" do
      assert_select "input#deposit-amount[value=?]", "800"
      assert_select "select#deposit-kind option[value=amount][selected]"
      assert_select ".error-text", /at most \$770\.00/
    end
    post admin_quote_deposits_path(@quote), params: { amount: "770", deposit_kind: "amount" }
    assert_equal 770_00, latest.total_cents
    get admin_quote_path(@quote)
    assert_select "#quote-take-deposit", 0, "no room left"
  end

  test "deposits on the staff and client pages, the final invoice's credit after tax and the export" do
    deposit = pay!(send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "300", by: @owner) }))

    get admin_invoice_path(deposit)
    assert_select "h1", /Deposit invoice #{deposit.number}/
    assert_select "#invoice-deposit", /money up front for the quote/
    get admin_quote_path(@quote)
    assert_select "#quote-deposits", /#{deposit.number}.*Paid \$300\.00 · taken off \$0\.00/m
    assert_select "#quote-deposit-totals", /Deposit left\s*\$300\.00/
    assert_select "#quote-progress-deposits", /Deposits paid\s*\$300\.00/
    assert_select "#invoices", /Deposit invoice #{deposit.number}/

    get client_link_path(as_business(@business) { deposit.client_link! }.token)
    assert_select ".quote-doc-kicker", /Deposit invoice #{deposit.number}/
    assert_select "#invoice-deposit-note", /A deposit for quote #{@quote.number}/
    get client_link_path(as_business(@business) { @quote.client_link! }.token)
    assert_select "#quote-progress-deposits", /Deposit left\s*Comes off the next invoice for the work\.\s*\$300\.00/
    assert_select "#quote-still-expected", "$1,100.00", "still expected is before deposits"

    job = make
    as_business(@business) { job.reload.complete!(by: @owner) }
    post admin_job_invoices_path(job)
    final = latest
    get edit_admin_invoice_path(final)
    assert_select "#quote_totals .quote-totals-deposit", /Deposit applied from #{deposit.number}\s*−\$300\.00/
    assert_select "#quote_totals .quote-totals-total", /\$800\.00/
    as_business(@business) { final.reload.mark_sent!(by: @owner, channel: "link") }
    get client_link_path(as_business(@business) { final.client_link! }.token)
    assert_select ".quote-doc-totals", /State \(10%\)\s*\$100\.00\s*Deposit applied from #{deposit.number}\s*−\$300\.00\s*Total\s*\$800\.00/
    get client_link_path(as_business(@business) { @quote.client_link! }.token)
    assert_select "#quote-billed-so-far", "$1,100.00"
    assert_select "#quote-still-expected", "$0.00"
    assert_select "#quote-progress-deposits", /Taken off invoices\s*\$300\.00/

    get download_admin_data_exports_path("invoices")
    rows = CSV.parse(response.body.delete_prefix("﻿"), headers: true)
    assert_equal [ "deposit", "0.00", "", "0.00", "" ], rows.find { _1["Invoice number"] == deposit.number }.values_at("Kind", "Deposits applied", "Deposits applied from", "Deposits taken back", "Takes back deposit")
    assert_equal [ "work", "300.00", deposit.number, "0.00", "0.00" ], rows.find { _1["Invoice number"] == final.number }.values_at("Kind", "Deposits applied", "Deposits applied from", "Deposits taken back", "Credits before tax")
  end

  test "a refund after applying shows the deposit over-applied; with no work left, Take back bills it" do
    deposit = pay!(send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "300", by: @owner) }))
    post admin_quote_invoices_path(@quote)
    send!(latest)
    as_business(@business) { deposit.reload.change_payment!(deposit.payments.sole, by: @owner, reason: "Refunded", amount: "200") }

    get admin_quote_path(@quote)
    assert_select "#quote-deposit-over-applied", /Deposit over-applied \$100\.00/
    assert_select "button#quote-take-back", "Take back"
    post admin_quote_take_back_path(@quote)
    back = latest
    assert_redirected_to edit_admin_invoice_path(back)
    get admin_quote_path(@quote)
    assert_select "#invoices", /Deposit take-back invoice #{back.number}/
    get preview_admin_invoice_path(back)
    assert_select ".quote-doc-kicker", /Deposit take-back invoice #{back.number}/
    assert_equal [ "take_back", 100_00, deposit.id ], [ back.kind, back.total_cents, back.deposit_invoice_id ]
    get edit_admin_invoice_path(back)
    assert_select "#invoice-take-back", /Takes back what was refunded of deposit #{deposit.number}/
    get admin_quote_path(@quote)
    assert_select "#quote-deposit-over-applied", 0
    assert_select "#quote-deposit-totals", /Taken off invoices\s*\$300\.00\s*Refunded, then billed back\s*\+\$100\.00\s*Deposit left\s*\$0\.00/
    post admin_quote_take_back_path(@quote)
    assert_equal "Couldn't take it back: No deposit on #{@quote.number} is over-applied.", flash[:alert]
  end

  test "unused deposit money on a closed quote" do
    pay!(send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "300", by: @owner) }))
    as_business(@business) { @quote.reload.drop_work!("d", quantity: nil, note: "Not this year", by: @owner) }
    get admin_quote_path(@quote)
    assert_select "#quote-deposit-unused", /Unused deposit \$300\.00/
    get client_link_path(as_business(@business) { @quote.client_link! }.token)
    assert_select "#quote-deposit-unused", 0, "staff only"
  end

  test "the job done but not billed yet: neither page says to refund the deposit (#771)" do
    pay!(send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "300", by: @owner) }))
    job = make
    as_business(@business) { job.reload.complete!(by: @owner) }
    link = client_link_path(as_business(@business) { @quote.client_link! }.token)
    read = lambda do
      get admin_quote_path(@quote)
      assert_select "#quote-deposit-unused", 0
      get link
      assert_select "#quote-progress-deposits", text: /to be refunded/, count: 0
      assert_select "#quote-progress-deposits", /Deposit left\s*Comes off the next invoice for the work\.\s*\$300\.00/
    end
    read.call
    invoice = as_business(@business) { Invoice.from_job!(job.reload, by: @owner) }
    read.call
    send!(invoice)
    get link
    assert_select "#quote-deposit-left", "$0.00"
  end

  test "a deposit bigger than the work left: both pages say what won't be used before the invoice goes out" do
    pay!(send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "800", by: @owner) }))
    job = make
    as_business(@business) { job.reload.line_items.first.update!(unit_price_cents: 300_00) }
    link = client_link_path(as_business(@business) { @quote.client_link! }.token)
    get admin_quote_path(@quote)
    assert_select "#quote-deposit-spare", /\$470\.00 of the deposit won't be used\s*The work left to bill only takes \$330\.00\./
    assert_select "#quote-deposit-unused", 0
    get link
    assert_select "#quote-deposit-left", "$330.00"
    assert_select "#quote-progress-deposits [data-figure=deposit-spare]", /Deposit not needed\s*More than the work left comes to\. It's to be refunded unless work is added\.\s*\$470\.00/
    assert_select "#quote-deposit-spare", text: /don't collect it/, count: 0
    progress = send!(as_business(@business) { WorkBilling.bill_progress!(job.reload, by: @owner, percent: "50") })
    get client_link_path(as_business(@business) { progress.client_link! }.token)
    assert_select "#invoice-deposit-left", "$165.00"
    assert_select "#invoice-deposit-spare", "$635.00"
    as_business(@business) { job.reload.complete!(by: @owner) }
    send!(as_business(@business) { Invoice.from_job!(job.reload, by: @owner) })
    get admin_quote_path(@quote)
    assert_select "#quote-deposit-spare", 0
    assert_select "#quote-deposit-unused", /Unused deposit \$635\.00/
    get link
    assert_select "#quote-progress-deposits", /Unused deposit, to be refunded\s*\$635\.00/
  end

  test "a part-paid deposit bigger than the work left: staff are told not to collect the rest of it" do
    deposit = send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "800", by: @owner) })
    as_business(@business) { deposit.record_payment!(by: @owner, amount: "500", received_on: @business.today, payment_method: "cash") }
    job = make
    as_business(@business) { job.reload.line_items.first.update!(unit_price_cents: 300_00) }
    get admin_quote_path(@quote)
    assert_select "#quote-deposit-spare", /refund \$170\.00 once the last invoice is sent.*still asks for \$300\.00: don't collect it unless you add work\./m
  end

  test "Owners, Admins and office roles take deposits; technicians and quote-only members can't" do
    assert_permission_matrix(owner: true, admin: true, technician: false) { post admin_quote_deposits_path(@quote), params: { amount: "1", deposit_kind: "amount" } }
    assert_permission_matrix(owner: true, admin: true, technician: false) { post admin_quote_take_back_path(@quote) }
    deposit = send!(as_business(@business) { QuoteDeposits.take!(@quote, kind: "amount", value: "300", by: @owner) })
    assert_permission_matrix(owner: true, admin: true, technician: false) { patch release_admin_invoice_path(deposit) }

    @business.update!(plan_overrides: { "features" => { "custom_roles" => true }, "limits" => { "team_members" => nil } })
    office = as_business(@business) { Role.create!(name: "Coordinator", permissions: %w[office]) }
    quoting = as_business(@business) { Role.create!(name: "Estimator", permissions: %w[quote_requests send_own_quotes]) }
    [ [ office, :redirect ], [ quoting, :forbidden ] ].each do |role, expected|
      user = User.create!(email: "#{role.name.downcase}@example.com", password: "password123", first_name: role.name, confirmed_at: Time.current)
      BusinessUser.create!(user:, business: @business, role: "custom", role_id: role.id)
      sign_in user
      post switch_admin_business_path, params: { business: @business.uid }
      post admin_quote_deposits_path(@quote), params: { amount: "1", deposit_kind: "amount" }
      assert_response expected, role.name
      sign_out user
    end
  end

  test "another business's quotes aren't found" do
    theirs = as_business(businesses(:two)) do
      client = Client.create!(display_name: "Zed", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ])
      quote = Quote.create!(client:, title: "Theirs")
      quote.update_columns(status: "approved")
      quote
    end
    assert_not_found_across_businesses { post admin_quote_deposits_path(theirs), params: { amount: "1", deposit_kind: "amount" } }
    assert_not_found_across_businesses { post admin_quote_take_back_path(theirs) }
  end
  # #645 (owner, D1): a job without a quote takes its own deposits.
  def lone_job(business = @business) = as_business(business) do
    client = Client.create!(display_name: "Sam Ray", contact_methods_attributes: [ { kind: "phone", value: "5550100101" } ])
    Job.create!(client:, title: "Water heater", line_items_attributes: [ { name: "Water heater", quantity: 1, unit_price: "2070" } ])
  end

  test "#645: a job without a quote takes a deposit before the work; the client sees it as a deposit; progress after" do
    job = lone_job
    get admin_job_path(job)
    assert_select "#job-progress-invoice", 0
    assert_select "#quote-take-deposit-dialog form[action=?]", admin_job_deposits_path(job) do
      assert_select "select#deposit-kind option[value=percent][selected]", /% of the job's total/
      assert_select ".help", /The job's total is \$2,070\.00\. At most \$2,070\.00/
    end
    post admin_job_deposits_path(job), params: { amount: "3000", deposit_kind: "amount" }
    assert_redirected_to admin_job_path(job)
    assert_equal "3000", flash[:deposit]["value"], "too much comes back to the dialog"
    post admin_job_deposits_path(job), params: { amount: "50", deposit_kind: "percent" }
    deposit = latest
    assert_redirected_to edit_admin_invoice_path(deposit)
    assert_equal "Deposit invoice #{deposit.number} started for job #{job.number}. Send it when it's ready.", flash[:notice]
    send!(deposit)
    pay!(deposit)
    get admin_job_path(job)
    assert_select "#job-deposits", /Deposits: \$1,035\.00 paid,\s*\$0\.00 taken off invoices, \$1,035\.00 left/
    get admin_invoice_path(deposit)
    assert_select "#invoice-deposit", /money up front for the job/
    get client_link_path(as_business(@business) { deposit.client_link! }.token)
    assert_select "#invoice-deposit-note", /A deposit for this work/

    as_business(@business) { job.reload.update_columns(status: "in_progress") }
    get admin_job_path(job)
    assert_select "button#job-progress-invoice", /Create progress invoice/
    assert_select "#job-progress-invoice-deposit-note", /Deposits paid: \$1,035\.00/
    assert_select "#job-deposits", text: /more than the work left/, count: 0
    send!(as_business(@business) { WorkBilling.bill_progress!(job.reload, by: @owner, percent: "80") })
    get admin_job_path(job)
    assert_select "#job-deposits", /\$621\.00 is more than the work left comes to\. Unless you add work, refund it once the last invoice is sent\./
  end

  test "#645: office roles take a job's deposit; technicians can't; another business's job isn't found; a quote's job uses the quote" do
    job = lone_job
    assert_not_found_across_businesses { post admin_job_deposits_path(lone_job(businesses(:two))), params: { amount: "1", deposit_kind: "amount" } }
    post admin_job_deposits_path(make), params: { amount: "1", deposit_kind: "amount" }
    assert_match "take the deposit on the quote", flash[:alert]
    assert_permission_matrix(owner: true, admin: true, technician: false) { post admin_job_deposits_path(job), params: { amount: "1", deposit_kind: "amount" } }
  end
end
