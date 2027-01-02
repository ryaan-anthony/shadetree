require "test_helper"

# PAY-07: deposits. The money must agree at every step: the client's Billed so far and Still
# expected (QTE-09, before deposits), the deposits paid, applied and left, a progress invoice's
# Left to bill, and what each invoice is due. `check!` asserts the books balance:
#
#   what the client is due on every invoice that went out (deposits and take-backs included)
#     = billed (work, before deposits) + deposits asked − deposits applied
#   still expected = left to bill on any progress invoice
#   once everything is billed and paid: paid in total = the work's total
class DepositsTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    as_business(@business) { @business.update!(auto_create_jobs: false) }
  end

  # Trees 10 × $100, gutters 1 × $200, shed 1 × $500: $1,700, + 10% tax unless tax: nil.
  def approved_quote(tax: 10, discount: nil, lines: nil, prices_include_tax: false)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ], properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.tax_rate_list = tax ? [ Pricing::TaxRate.new(name: "State", percent: tax) ] : []
      quote.prices_include_tax = prices_include_tax
      quote.set_discount("amount", discount) if discount
      quote.sync_line_items(lines || [ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100" },
                                       { "key" => "g", "name" => "Gutters", "quantity" => "1", "unit_price" => "200" },
                                       { "key" => "s", "name" => "Shed", "quantity" => "1", "unit_price" => "500" } ])
      quote.save!
      quote.mark_sent!(by: @owner, channel: "link")
      quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
      quote.reload
    end
  end

  def line(key) = as_business(@business) { @quote.line_items.find_by!(key:).reload }
  def make(**quantities) = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: quantities.to_h { [ line(_1.to_s).id, _2.to_s ] }) }
  def complete(job) = as_business(@business) { job.reload.complete!(by: @owner); job.reload }
  def deposit!(value, kind: "amount") = as_business(@business) { QuoteDeposits.take!(@quote.reload, kind:, value: value.to_s, by: @owner) }
  def send!(invoice) = as_business(@business) { invoice.reload.mark_sent!(by: @owner, channel: "link") && invoice.reload }
  def pay!(invoice, cents = nil) = as_business(@business) { invoice.reload.record_payment!(by: @owner, amount: Money.new(cents || invoice.reload.balance.cents, invoice.currency).to_s, received_on: @business.today, payment_method: "cash") && invoice.reload }
  def bill_job!(job) = as_business(@business) { Invoice.from_job!(job.reload, by: @owner) }
  def bill_quote!(**options) = as_business(@business) { Invoice.from_quote!(@quote.reload, by: @owner, **options) }
  def totals = as_business(@business) { @quote.reload.progress.totals }
  def deposits = totals.deposits
  # What to do about money owed to the client: [step, the invoice, what to refund first], and the words.
  def advice
    as_business(@business) do
      ledger = BillingLedger.new(quote: @quote.reload)
      owed = OwedToClient.new(ledger)
      [ owed.step, owed.invoice, owed.paid, ApplicationController.helpers.owed_to_client_step(ledger, ledger.summary[:owed]) ]
    end
  end
  def not_going_ahead!(job) = as_business(@business) { job.reload.cancel!(by: @owner, work: "not_going_ahead", notify_client: false) }
  def owed_back!(invoice, cents)
    as_business(@business) do
      assert invoice.reload.record_refund!(invoice.payments.first, by: @owner, kind: "owed_back", amount: Money.new(cents, "USD"), refunded_on: @business.today, reason: "Owed")
    end
  end
  def bill_again!(invoice, job)
    as_business(@business) { invoice.reload.void!(reason: "Too high", by: @owner) }
    send!(bill_job!(job))
  end
  MOW_AND_HEDGE = [ { "key" => "a", "name" => "Mowing", "quantity" => "1", "unit_price" => "300" }, { "key" => "b", "name" => "Hedges", "quantity" => "1", "unit_price" => "200" } ].freeze

  def room = as_business(@business) { QuoteDeposits.new(@quote.reload).room_cents }
  def due(invoice) = as_business(@business) { invoice.reload.total_cents }
  def credits(invoice) = as_business(@business) { invoice.reload.credits.select(&:after_tax?).map { [ _1.kind, _1.source_invoice.number, _1.amount_cents ] } }
  # A refund the provider reports, and staff say the client still owes it (PAY-09 asks them): what
  # the deposit no longer has comes back as PAY-07 has it.
  def refund!(deposit, payment, cents)
    as_business(@business) do
      report_refunds!(deposit, payment, cents)
      deposit.reload.refunds_under_review.each { |refund| deposit.decide_refund!(refund, kind: "still_owed", by: @owner, due_on: @business.today + 14) }
    end
  end
  def pay_online!(deposit, cents, id) = as_business(@business) { deposit.reload.record_online_payment!(intent_id: id, amount_cents: cents, currency: "usd").first }
  def unpaid_when_last(invoice) = as_business(@business) { QuoteDeposits.new(@quote.reload).unpaid_when_last(invoice.reload).map { [ _1.invoice.number, _1.owed, _1.invoice.voidable? ] } }
  def balance(invoice) = as_business(@business) { [ invoice.reload.status, invoice.balance.cents ] }
  AB = [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" }, { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ].freeze

  # Once everything is billed and the client pays every invoice still owed, what they paid in all
  # (refunds and lost disputes out) is the work's total: nothing twice, nothing missing.
  # Pays every balance, again and again until nothing is owed, so a balance that reopens once paid
  # (overpayment) shows.
  def settle!(message = "everything paid: net paid = the work's total")
    as_business(@business) do
      10.times do
        owing = Invoice.where(client_id: @quote.client_id, status: Invoice::OUTSTANDING).order(:id).select { _1.balance.positive? }
        break if owing.empty?

        owing.each { _1.record_payment!(by: @owner, amount: _1.balance.to_s, received_on: @business.today, payment_method: "cash") }
      end
      t = @quote.reload.progress.totals
      assert_equal 0, t.still_expected, "settle! needs everything billed"
      net = Payment.where(invoice_id: Invoice.where(client_id: @quote.client_id).select(:id)).counted_sum.to_i
      assert_equal t.work_total, net, message
      assert_equal 0, Invoice.where(client_id: @quote.client_id).owed(today: @business.today)[:outstanding].sum(&:cents), "nothing left owed"
    end
  end

  # The books balance: what went out to the client (all invoices that went out, not void) is the
  # work billed plus the deposits asked, less what deposits paid for.
  def check!(message = nil)
    as_business(@business) do
      quote = @quote.reload
      t = quote.progress.totals
      sent = Invoice.where(quote_id: quote.id).where.not(sent_at: nil).where.not(status: "void").to_a
      assert_equal t.billed + t.deposits.asked - t.deposits.applied, sent.sum(&:total_cents), message || "invoices due = billed + deposits − applied (take-backs count against applied)"
      assert_equal t.work_total, t.billed + t.still_expected, message
      # Everything billed and paid: what the client paid in all is the work's total.
      if t.still_expected.zero? && Invoice.where(client_id: quote.client_id).where.not(status: %w[void draft paid]).none? && t.deposits.left.zero?
        net = Payment.where(invoice_id: Invoice.where(client_id: quote.client_id).select(:id)).counted_sum.to_i
        assert_equal t.work_total, net, message || "everything paid: net paid = the work's total"
      end
      t
    end
  end

  test "owed to the client when the deposit paid for the work: bill that invoice again, as there's no payment to refund" do
    approved_quote(tax: nil, discount: "50", lines: MOW_AND_HEDGE)
    pay!(send!(deposit!("400")))
    mowing = complete(make(a: 1))
    invoice = send!(bill_job!(mowing))
    not_going_ahead!(make(b: 1))
    assert_equal [ 30_00, 100_00 ], [ totals.owed, deposits.left ]
    assert_equal [ :bill_again, invoice, [], "Void #{invoice.number} and bill it again. Anything left goes back into their deposit, to refund." ], advice

    bill_again!(invoice, mowing)
    assert_equal [ 0, 130_00 ], [ totals.owed, deposits.left ], "the discount is back in the deposit, to refund"
  end

  test "dropping the last of the work a deposit paid for says what's owed, and the steps once it's dropped" do
    approved_quote(tax: nil, discount: "50", lines: MOW_AND_HEDGE)
    pay!(send!(deposit!("400")))
    invoice = send!(bill_job!(complete(make(a: 1))))
    hedges = make(b: 1)
    helper = ApplicationController.helpers
    as_business(@business) { assert_equal "you'll owe Pat Lee $30.00. The quote will then say what to do.", helper.discount_if_dropped(@quote.reload, job: hedges.reload) }
    not_going_ahead!(hedges)
    as_business(@business) { assert_equal " You owe Pat Lee $30.00. Void #{invoice.number} and bill it again. Anything left goes back into their deposit, to refund.", helper.discount_dropped_notice(@quote.reload) }
  end

  test "owed to an erased client when the deposit paid for the work: a refund, as nothing can be billed again" do
    approved_quote(tax: nil, discount: "50", lines: MOW_AND_HEDGE)
    pay!(send!(deposit!("400")))
    send!(bill_job!(complete(make(a: 1))))
    not_going_ahead!(make(b: 1))
    as_business(@business) { @quote.client.update_columns(erased_at: Time.current) }
    assert_equal [ :refund, nil ], advice.first(2)
  end

  test "owed to the client when the deposit paid for some of it: refund what they paid, then bill it again" do
    approved_quote(tax: nil, discount: "50", lines: MOW_AND_HEDGE)
    pay!(send!(deposit!("280")))
    mowing = complete(make(a: 1))
    invoice = send!(bill_job!(mowing))
    pay!(invoice)
    not_going_ahead!(make(b: 1))
    assert_equal 30_00, totals.owed
    assert_equal [ :refund_then_bill_again, nil, [ invoice ], "First refund the $20.00 they paid on #{invoice.number}. Then you'll see what to void and bill again." ], advice

    owed_back!(invoice, 20_00)
    assert_equal [ :bill_again, invoice, [] ], advice.first(3)
    bill_again!(invoice, mowing)
    assert_equal [ 0, 10_00 ], [ totals.owed, deposits.left ], "$280 and $20 paid, $20 refunded, $270 of work"
  end

  # No one invoice can take the discount, and the two were paid by the deposit and a little more.
  test "owed to the client when no one invoice will do: refund what they paid, then bill it all again" do
    lines = [ 60, 80, 360 ].zip(%w[a b c]).map { |price, key| { "key" => key, "name" => key, "quantity" => "1", "unit_price" => price.to_s } }
    approved_quote(tax: nil, discount: "300", lines:)
    pay!(send!(deposit!("130")))
    jobs = [ complete(make(a: 1)), complete(make(b: 1)) ]
    invoices = jobs.map { send!(bill_job!(_1)) }
    pay!(invoices.last)
    not_going_ahead!(make(c: 1))
    assert_equal [ 84_00, :refund_then_bill_again, [ invoices.last ] ], [ totals.owed, *advice.values_at(0, 2) ]

    owed_back!(invoices.last, 10_00)
    step, _, _, words = advice
    assert_equal [ :bill_all_again, "Void all their invoices for this work, newest first, and bill the finished work again. Anything left goes back into their deposit, to refund." ], [ step, words ]
    as_business(@business) { invoices.reverse_each { _1.reload.void!(reason: "Too high", by: @owner) } }
    jobs.each { send!(bill_job!(_1)) }
    assert_equal [ 0, 74_00 ], [ totals.owed, deposits.left ], "$130 paid, $56 of work"
  end

  test "owed to the client, two invoices each part paid by a deposit, one refunded already: it names both, and never $0.00" do
    lines = [ 300, 200, 100 ].zip(%w[a b c]).map { |price, key| { "key" => key, "name" => key, "quantity" => "1", "unit_price" => price.to_s } }
    approved_quote(tax: nil, discount: "60", lines:)
    invoices = [ [ :a, "280" ], [ :b, "190" ] ].map do |key, deposit|
      pay!(send!(deposit!(deposit)))
      send!(bill_job!(complete(make(key => 1)))).tap { pay!(_1) }
    end
    jobs = as_business(@business) { invoices.map(&:job) }
    owed_back!(invoices.first, 5_00)
    not_going_ahead!(make(c: 1))
    assert_equal "First refund the $25.00 they paid on #{invoices.map(&:number).to_sentence}. Then you'll see what to void and bill again.", advice.last
    steps = []
    while advice.first == :refund_then_bill_again
      steps << advice.last
      owed_back!(advice[2].first, [ 5_00, as_business(@business) { advice[2].first.reload.amount_paid_cents } ].min) # a bit at a time, and it still says what's left
    end
    assert steps.any?
    assert steps.none? { _1.include?("$0.00") }
    step, invoice = advice
    assert_includes %i[bill_again bill_all_again], step
    voided = invoice ? [ invoice ] : invoices.reverse
    as_business(@business) { voided.each { _1.reload.void!(reason: "Too high", by: @owner) } }
    jobs.select { |job| voided.map(&:job_id).include?(job.id) }.each { send!(bill_job!(_1)) }
    assert_equal 0, totals.owed
  end

  test "owed to the client when what they paid reaches it: a refund, whatever a deposit paid" do
    approved_quote(tax: nil, discount: "50", lines: MOW_AND_HEDGE)
    pay!(send!(deposit!("100")))
    pay!(send!(bill_job!(complete(make(a: 1)))))
    not_going_ahead!(make(b: 1))
    assert_equal [ :refund, "Refund it to them." ], advice.values_at(0, 3)
  end

  test "take a deposit: a fixed amount or a percent of the quote's total, one untaxed line, marked as a deposit" do
    approved_quote # $1,870 with tax
    fixed = deposit!("300")
    as_business(@business) do
      assert_equal [ "deposit", "draft", 300_00, 0 ], [ fixed.kind, fixed.status, fixed.total_cents, fixed.tax_cents ]
      line = fixed.line_items.sole
      assert_equal [ "Deposit for #{@quote.number}", false, 30_000 ], [ line.name, line.taxable, line.unit_price_cents ]
      assert_equal "Deposit invoice", fixed.kind_label
      assert_equal "Deposit for #{@quote.number}", fixed.kind_note
    end
    percent = deposit!("30", kind: "percent")
    assert_equal 561_00, due(percent), "30% of $1,870.00"
    assert_equal 1_870_00 - 300_00 - 561_00, room, "a quote can have several; drafts hold room too"
    assert_equal 0, deposits.count, "only sent deposits are listed"
    check!
  end

  test "the cap: still expected less deposits not yet applied, checked when taken, saved and sent" do
    approved_quote(tax: nil) # $1,700
    error = assert_raises(QuoteDeposits::Refused) { deposit!("1700.01") }
    assert_equal "A deposit on #{@quote.number} can be at most $1,700.00: what's still expected, minus deposits not yet taken off an invoice.", error.message
    first = deposit!("1000")
    assert_raises(QuoteDeposits::Refused) { deposit!("701") }
    second = deposit!("700")
    assert_equal 0, room
    error = assert_raises(QuoteDeposits::Refused) { deposit!("1") }
    assert_match "Nothing is left to take a deposit for", error.message

    as_business(@business) do
      first.reload.line_items.to_a.first.unit_price_cents = 1_000_01
      assert_not first.save
      assert_match "can be at most $1,000.00", first.errors.full_messages.to_sentence
    end
    send!(first)
    # Room shrinks when work is dropped: sending checks again.
    as_business(@business) { @quote.reload.drop_work!("s", quantity: nil, note: nil, by: @owner) }
    error = assert_raises(ActiveRecord::RecordInvalid) { send!(second) }
    assert_match "can be at most $200.00", error.message
    assert_raises(QuoteDeposits::Refused) { deposit!("0", kind: "amount") }
    assert_raises(QuoteDeposits::Refused) { deposit!("101", kind: "percent") }
    assert_raises(QuoteDeposits::Refused) { deposit!("abc") }
  end

  test "a deposit can't be taxed, discounted or carry more lines" do
    approved_quote
    deposit = deposit!("100")
    as_business(@business) do
      deposit.reload.line_items.to_a.first.taxable = true
      assert_not deposit.valid?
      assert_includes deposit.errors.full_messages, "A deposit isn't taxed: tax is charged on the work's invoices."
      deposit.reload.line_items.build(key: "x", name: "Extra", quantity: 1, unit_price_cents: 100, taxable: false, position: 1)
      assert_not deposit.valid?
      assert_includes deposit.errors.full_messages, "A deposit has one line, its amount."
      deposit.reload.set_discount("amount", "10")
      assert_not deposit.valid?
    end
  end

  test "deposit then progress then final: credited after tax, Billed and Still expected agree at every step" do
    approved_quote # $1,870 with tax
    deposit = deposit!("300")
    send!(deposit)
    t = check!
    assert_equal [ 0, 1_870_00, 300_00, 0, 0 ], [ t.billed, t.still_expected, t.deposits.asked, t.deposits.paid, t.deposits.left ]
    pay!(deposit)
    t = check!
    assert_equal [ 300_00, 0, 300_00 ], [ t.deposits.paid, t.deposits.applied, t.deposits.left ]
    assert_equal 1_870_00 - 300_00, room

    job = make(t: 10, g: 1, s: 1)
    progress = as_business(@business) { WorkBilling.bill_progress!(job.reload, by: @owner, percent: "50") }
    assert_equal 935_00, due(progress), "50% of what's left, with tax"
    assert_empty credits(progress), "deposits credit work invoices only, not progress invoices"
    send!(progress)
    t = check!
    assert_equal [ 935_00, 935_00 ], [ t.billed, t.still_expected ]
    summary = as_business(@business) { progress.reload.progress_summary }
    assert_equal [ 935_00, 935_00 ], [ summary[:left].cents, t.still_expected ], "Left to bill is Still expected"
    assert_equal [ 300_00, 300_00 ], [ summary[:deposit_paid].cents, summary[:deposit_left].cents ]
    pay!(progress)

    final = bill_job!(complete(job))
    assert_equal [ [ "deposit", deposit.number, 300_00 ] ], credits(final)
    assert_equal 935_00 - 300_00, due(final), "progress credited before tax, then the deposit after"
    as_business(@business) do
      priced = final.reload.totals
      assert_equal [ 935_00, -300_00, 635_00 ], [ priced.charged.cents, priced.after_tax_total.cents, priced.total.cents ]
    end
    t = check!
    assert_equal [ 935_00, 935_00, 300_00 ], [ t.billed, t.still_expected, t.deposits.left ], "a draft applies nothing yet"
    send!(final)
    t = check!
    assert_equal [ 1_870_00, 0, 300_00, 0 ], [ t.billed, t.still_expected, t.deposits.applied, t.deposits.left ]
    pay!(final)
    paid = as_business(@business) { Invoice.where(quote_id: @quote.id).sum(:amount_paid_cents) }
    assert_equal 1_870_00, paid, "the client paid the quote once"
  end

  test "partly paid deposits: only what's been paid is applied; the rest stays owed on the deposit" do
    approved_quote(tax: nil)
    deposit = send!(deposit!("500"))
    pay!(deposit, 200_00)
    assert_equal [ 500_00, 200_00, 200_00 ], deposits.to_h.values_at(:asked, :paid, :left)
    final = bill_quote!
    assert_equal [ [ "deposit", deposit.number, 200_00 ] ], credits(final)
    assert_equal 1_500_00, due(final)
    pay!(deposit) # the rest is paid before the final goes: the draft takes it
    assert_equal [ [ "deposit", deposit.number, 500_00 ] ], credits(final)
    send!(final)
    assert_equal 1_200_00, due(final)
    check!
    owed = as_business(@business) { Invoice.where(client_id: @quote.client_id).owed(today: @business.today)[:outstanding].sum(&:cents) }
    assert_equal 1_200_00, owed, "the client's balance: the paid deposit and the final net of it, nothing twice"
  end

  test "several deposits, oldest first, a deposit larger than later invoices, until used up" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" },
                                      { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ])
    older = pay!(send!(deposit!("500")))
    newer = pay!(send!(deposit!("300")))
    a = make(a: 1)
    b = make(b: 1)

    first = bill_job!(complete(a))
    assert_equal [ [ "deposit", older.number, 400_00 ] ], credits(first), "up to its total due, oldest first"
    send!(first)
    assert_equal [ "paid", 0 ], as_business(@business) { [ first.reload.status, first.total_cents ] }, "a sent invoice the deposit fully covers is Paid"
    t = check!
    assert_equal [ 800_00, 400_00, 400_00 ], [ t.deposits.paid, t.deposits.applied, t.deposits.left ]

    second = send!(bill_job!(complete(b)))
    assert_equal [ [ "deposit", older.number, 100_00 ], [ "deposit", newer.number, 300_00 ] ], credits(second)
    assert_equal 200_00, due(second)
    t = check!
    assert_equal [ 1_000_00, 0, 800_00, 0 ], [ t.billed, t.still_expected, t.deposits.applied, t.deposits.left ]
  end

  test "a draft works its deposit credit out again when it's sent" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" } ])
    deposit = pay!(send!(deposit!("300")))
    final = bill_quote!
    assert_equal [ [ "deposit", deposit.number, 300_00 ] ], credits(final)
    # Stale, as if worked out before something changed: sending works it out again under the lock.
    as_business(@business) { InvoiceCredit.where(invoice_id: final.id, kind: "deposit").update_all(amount_cents: 1) }
    send!(final)
    assert_equal [ [ "deposit", deposit.number, 300_00 ] ], credits(final)
    assert_equal 100_00, due(final)
  end

  test "the $0 rule looks at the total before credits" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" } ])
    pay!(send!(deposit!("400")))
    final = bill_quote!
    as_business(@business) do
      assert_equal 0, final.reload.total_cents
      assert final.sendable_total?, "it charges $400.00 before the deposit"
    end
  end

  test "a void frees what it applied; the drafts work it out again; a deposit applied can't be voided first" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" },
                                      { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ])
    deposit = pay!(send!(deposit!("500")))
    a = complete(make(a: 1))
    b = complete(make(b: 1))
    first = send!(bill_job!(a))
    second = bill_job!(b)
    assert_equal [ [ "deposit", deposit.number, 100_00 ] ], credits(second)

    as_business(@business) do
      assert deposit.reload.credited_later?
      assert_not deposit.voidable?
      assert_raises(ArgumentError) { deposit.void!(reason: "Oops", by: @owner) }
      first.reload.void!(reason: "Wrong job", by: @owner)
    end
    assert_equal [ [ "deposit", deposit.number, 500_00 ] ], credits(second), "the draft takes what the void freed"
    check!
    rebill = bill_job!(a)
    send!(second)
    assert_empty credits(rebill), "nothing left once the other took it all"
    assert_equal 400_00, due(rebill)
    send!(rebill)
    t = check!
    assert_equal [ 1_000_00, 0, 500_00, 0 ], [ t.billed, t.still_expected, t.deposits.applied, t.deposits.left ]
  end

  test "a voided deposit (never paid) leaves the cap and applies nothing" do
    approved_quote(tax: nil)
    deposit = send!(deposit!("500"))
    assert_equal 1_200_00, room
    as_business(@business) { deposit.reload.void!(reason: "Not needed", by: @owner) }
    assert_equal 1_700_00, room
    final = bill_quote!
    assert_empty credits(final)
    t = check!
    assert_equal 0, t.deposits.count
  end

  test "a refund after applying: sent invoices don't change, the quote shows it over-applied, the next work invoice takes it back" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" },
                                      { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ])
    deposit = send!(deposit!("300"))
    payment = as_business(@business) { deposit.reload.record_online_payment!(intent_id: "pi_dep", amount_cents: 300_00, currency: "usd").first }
    first = send!(bill_job!(complete(make(a: 1))))
    assert_equal 100_00, due(first)
    b = complete(make(b: 1))
    draft = bill_job!(b)
    assert_equal 600_00, due(draft)

    refund!(deposit, payment, 100_00)
    assert_equal 100_00, due(first), "sent invoices don't change"
    t = check!
    assert_equal [ 200_00, 300_00, 0, 100_00 ], [ t.deposits.paid, t.deposits.applied, t.deposits.left, t.deposits.over_applied ]
    assert_equal [ [ "take_back", deposit.number, 100_00 ] ], credits(draft), "the draft takes it back"
    assert_equal 700_00, due(draft)
    as_business(@business) { assert_equal "Deposit refunded on #{deposit.number}", draft.reload.credits.sole.label }
    send!(draft)
    t = check!
    assert_equal [ 1_000_00, 0, 200_00, 0, 0 ], [ t.billed, t.still_expected, t.deposits.applied, t.deposits.left, t.deposits.over_applied ]
    as_business(@business) { assert_equal [ "paid", 0 ], [ deposit.reload.status, deposit.balance.cents ], "settled: the take-back asks for it once, the deposit doesn't reopen" }
    settle!
  end

  test "a refund with no work invoice left to come: Take back makes a take-back invoice" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" } ])
    deposit = send!(deposit!("300"))
    pay!(deposit)
    send!(bill_quote!)
    assert_raises(QuoteDeposits::Refused) { as_business(@business) { QuoteDeposits.take_back!(@quote.reload, by: @owner) } }
    as_business(@business) do
      payment = deposit.reload.payments.sole
      deposit.change_payment!(payment, by: @owner, reason: "Refunded half", amount: "150")
    end
    t = check!
    assert_equal 150_00, t.deposits.over_applied
    assert as_business(@business) { QuoteDeposits.new(@quote.reload).take_back? }
    back = as_business(@business) { QuoteDeposits.take_back!(@quote.reload, by: @owner).sole }
    as_business(@business) do
      assert_equal [ "take_back", 150_00, deposit.id, "Deposit refunded on #{deposit.number}" ], [ back.kind, back.total_cents, back.deposit_invoice_id, back.line_items.sole.name ]
    end
    assert_equal 0, deposits.over_applied, "a take-back draft holds it"
    send!(back)
    t = check!
    assert_equal [ 150_00, 150_00, 0 ], [ t.deposits.paid, t.deposits.applied, t.deposits.over_applied ]
    assert_raises(QuoteDeposits::Refused) { as_business(@business) { QuoteDeposits.take_back!(@quote.reload, by: @owner) } }
    as_business(@business) { assert_equal "paid", deposit.reload.status }
    settle!
  end

  test "a take-back can't take back more than is over-applied" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" } ])
    deposit = pay!(send!(deposit!("300")))
    send!(bill_quote!)
    as_business(@business) { deposit.reload.change_payment!(deposit.payments.sole, by: @owner, reason: "Refund", amount: "250") }
    back = as_business(@business) { QuoteDeposits.take_back!(@quote.reload, by: @owner).sole }
    as_business(@business) do
      back.reload.line_items.to_a.first.unit_price_cents = 51_00
      assert_not back.save
      assert_match "Only $50.00 of #{deposit.number} is over-applied", back.errors.full_messages.to_sentence
    end
  end

  test "unused deposit money once the quote closes" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" },
                                      { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ])
    pay!(send!(deposit!("700")))
    send!(bill_job!(complete(make(a: 1))))
    as_business(@business) { @quote.reload.drop_work!("b", quantity: nil, note: "Not needed", by: @owner) }
    t = check!
    assert as_business(@business) { @quote.reload.closed? }
    assert_equal [ 300_00, 300_00 ], [ t.deposits.left, t.deposits.unused ]
    assert_equal 0, t.still_expected
  end

  test "a deposit isn't unused while the finished work is still to bill (#771)" do
    approved_quote(tax: nil, lines: [ AB.first ])
    pay!(send!(deposit!("150")))
    job = complete(make(a: 1))
    assert as_business(@business) { @quote.reload.closed? }, "completing the last job closes the quote"
    assert_equal [ 150_00, 0 ], [ deposits.left, deposits.unused ], "not billed yet"
    draft = bill_job!(job)
    assert_equal [ 150_00, 0 ], [ deposits.left, deposits.unused ], "a draft will take it off"
    send!(draft)
    assert_equal [ 250_00, 0, 0 ], [ due(draft), deposits.left, deposits.unused ]
  end

  test "a deposit with nothing left to charge is unused, billed or not (#771)" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "1000" } ])
    pay!(send!(deposit!("500")))
    job = make(a: 1)
    pay!(send!(as_business(@business) { WorkBilling.bill_progress!(job.reload, by: @owner) }))
    assert_equal 0, deposits.unused, "the job isn't done"
    complete(job)
    assert_equal [ 0, 500_00 ], [ totals.still_expected, deposits.unused ], "$1,500 paid for $1,000 of work"
  end

  test "a deposit is unused when the job was completed with none of it done (#771)" do
    approved_quote(tax: nil, lines: [ AB.first ])
    pay!(send!(deposit!("150")))
    job = make(a: 1)
    as_business(@business) { job.reload.complete!(by: @owner, done: { job.line_items.sole.id => "0" }) }
    assert_equal 150_00, deposits.unused
  end

  test "a deposit past what the last of the work comes to is unused once that's billed (#771)" do
    approved_quote(tax: nil, lines: AB)
    pay!(send!(deposit!("700")))
    job = make(a: 1)
    as_business(@business) { @quote.reload.drop_work!("b", quantity: nil, note: nil, by: @owner) }
    complete(job)
    assert_equal [ 700_00, 0 ], [ deposits.left, deposits.unused ]
    send!(bill_job!(job))
    assert_equal [ 300_00, 300_00 ], [ deposits.left, deposits.unused ]
  end

  # Owner, 2026-12-26: an $800 deposit with $300 of work left says so before the invoice goes out.
  test "a deposit past what the work left comes to is said before the last invoice, and is what's unused after it" do
    approved_quote(tax: 10, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "300" }, { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ])
    pay!(send!(deposit!("800")))
    spare = -> { deposits.then { [ _1.left, _1.to_come_off, _1.spare, _1.unused ] } }
    assert_equal [ 800_00, 800_00, 0, 0 ], spare.call, "$990 of work left with tax"
    job = make(a: 1)
    as_business(@business) { @quote.reload.drop_work!("b", quantity: nil, note: nil, by: @owner) }
    assert_equal [ 800_00, 330_00, 470_00, 0 ], spare.call, "$330 with tax"
    complete(job)
    assert_equal [ 800_00, 330_00, 470_00, 0 ], spare.call, "the quote closed, the work not billed yet"
    draft = bill_job!(job)
    assert_equal [ 800_00, 330_00, 470_00, 0 ], spare.call, "on a draft"
    send!(draft)
    assert_equal [ 470_00, 0, 0, 470_00 ], spare.call
    assert_equal 330_00, deposits.applied, "what it said would come off"
  end

  test "a refund the next invoice takes back leaves more room for another deposit" do
    approved_quote(tax: nil, lines: AB)
    first = send!(deposit!("400"))
    payment = pay_online!(first, 400_00, "pi_spare")
    send!(bill_job!(complete(make(a: 1))))
    pay!(send!(deposit!("600")))
    refund!(first, payment, 100_00)
    job = make(b: 1)
    assert_equal [ 600_00, 100_00, 0 ], deposits.then { [ _1.left, _1.over_applied, _1.spare ] }
    as_business(@business) { job.line_items.sole.update!(unit_price_cents: 450_00) }
    assert_equal [ 550_00, 50_00 ], [ deposits.to_come_off, deposits.spare ], "$450 of work and $100 taken back"
    progress = send!(as_business(@business) { WorkBilling.bill_progress!(job.reload, by: @owner, percent: "20") })
    summary = as_business(@business) { progress.reload.progress_summary }
    assert_equal [ deposits.to_come_off, deposits.spare ], [ summary[:deposit_left].cents, summary[:deposit_spare].cents ], "the invoice and the quote agree"
    final = send!(bill_job!(complete(job)))
    assert_equal 460_00, credits(final).find { _1.first == "deposit" }.last, "$360 of work and $100 taken back"
  end

  test "a deposit isn't unused while a $0 last invoice still takes another one's refund back" do
    approved_quote(tax: nil, lines: AB)
    first = send!(deposit!("400"))
    payment = pay_online!(first, 400_00, "pi_zero")
    send!(bill_job!(complete(make(a: 1))))
    refund!(first, payment, 100_00)
    pay!(send!(deposit!("100")))
    job = make(b: 1)
    send!(as_business(@business) { WorkBilling.bill_progress!(job.reload, by: @owner) })
    complete(job)
    assert_equal [ 100_00, 0, 0 ], deposits.then { [ _1.to_come_off, _1.spare, _1.unused ] }
    final = send!(bill_job!(job))
    assert_equal [ 100_00, 100_00 ], credits(final).map(&:last), "the deposit pays for what's taken back"
    assert_equal [ 0, 0 ], deposits.then { [ _1.left, _1.unused ] }
  end

  test "a cent of rounding between drafts isn't said to be left over" do
    approved_quote(tax: "6.25", lines: %w[a b c].map { { "key" => _1, "name" => "Phase #{_1}", "quantity" => "1", "unit_price" => "33.37" } })
    pay!(send!(deposit!("100", kind: "percent")))
    drafts = %i[a b c].map { bill_job!(complete(make(_1 => 1))) }
    drafts.each do |draft|
      send!(draft)
      assert_equal 0, deposits.spare
    end
    assert_equal [ 0, 0 ], deposits.then { [ _1.left, _1.unused ] }
  end

  test "mixed tax and a quote discount: the deposit comes off after tax and the shares are unchanged" do
    approved_quote(discount: "170", lines: [ { "key" => "t", "name" => "Trees", "quantity" => "10", "unit_price" => "100" },
                                             { "key" => "p", "name" => "Permit", "quantity" => "1", "unit_price" => "700", "taxable" => "0" } ])
    as_business(@business) { assert_not line("p").taxable }
    # $1,700 − $170 = $1,530; trees $900 taxed ($90), permit $630 untaxed: $1,620
    assert_equal 1_620_00, totals.approved
    deposit = pay!(send!(deposit!("10", kind: "percent")))
    assert_equal 162_00, due(deposit)
    trees = make(t: 10)
    progress = send!(as_business(@business) { WorkBilling.bill_progress!(trees.reload, by: @owner, percent: "40") })
    check!
    first = bill_job!(complete(trees))
    as_business(@business) { first.reload.update!(quote_discount_applied: "all") }
    send!(first)
    t = check!
    assert_equal [ [ "deposit", deposit.number, 162_00 ] ], credits(first)
    permit = send!(bill_job!(complete(make(p: 1))))
    assert_empty credits(permit)
    t = check!
    assert_equal [ 1_620_00, 0, 162_00, 0 ], [ t.billed, t.still_expected, t.deposits.applied, t.deposits.left ]
    paid = [ deposit, progress, first, permit ].sum { due(_1) }
    assert_equal 1_620_00, paid, "deposit, progress and both finals add up to the quote"
  end

  test "prices that include tax: the deposit still comes off the total due" do
    approved_quote(prices_include_tax: true, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "550" } ])
    pay!(send!(deposit!("200")))
    final = send!(bill_quote!)
    assert_equal 350_00, due(final)
    t = check!
    assert_equal [ 550_00, 0, 200_00 ], [ t.billed, t.still_expected, t.deposits.applied ]
  end

  test "a staff discount on the final, and a revision can't take it below its deposit applied" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" } ])
    deposit = pay!(send!(deposit!("300")))
    final = bill_quote!
    as_business(@business) do
      final.reload.set_discount("amount", "50")
      final.save!
    end
    assert_equal [ [ "deposit", deposit.number, 300_00 ] ], credits(final)
    assert_equal 50_00, due(final)
    send!(final)
    t = check!
    assert_equal [ 350_00, 50_00 ], [ t.billed, t.extra_discount ]
    as_business(@business) do
      final.reload.revise!(by: @owner)
      final.reload.set_discount("amount", "150")
      assert_not final.save
      assert_equal [ "That takes #{final.number} below the deposit applied from #{deposit.number}. Void it and bill again instead." ], final.errors.full_messages
    end
  end

  test "R1: a refund after applying, taken back on the next invoice, is paid once" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" },
                                      { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ])
    deposit = send!(deposit!("300"))
    payment = as_business(@business) { deposit.reload.record_online_payment!(intent_id: "pi_r1", amount_cents: 300_00, currency: "usd").first }
    pay!(send!(bill_job!(complete(make(a: 1)))))
    draft = bill_job!(complete(make(b: 1)))
    refund!(deposit, payment, 100_00)
    as_business(@business) { assert_equal [ "paid", 0 ], [ deposit.reload.status, deposit.balance.cents ] }
    send!(draft)
    assert_equal 700_00, due(draft)
    check!
    settle!
  end

  test "R2: Take back with no work left, and the deposit doesn't reopen" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" } ])
    deposit = pay!(send!(deposit!("300")))
    pay!(send!(bill_quote!))
    as_business(@business) { deposit.reload.change_payment!(deposit.payments.sole, by: @owner, reason: "Refunded", amount: "150") }
    as_business(@business) { assert_equal [ "paid", 0 ], [ deposit.reload.status, deposit.balance.cents ] }
    send!(as_business(@business) { QuoteDeposits.take_back!(@quote.reload, by: @owner).sole })
    check!
    settle!
  end

  test "S12: a lost dispute on a deposit after applying is taken back once" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" },
                                      { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ])
    deposit = send!(deposit!("300"))
    payment = as_business(@business) { deposit.reload.record_online_payment!(intent_id: "pi_s12", amount_cents: 300_00, currency: "usd").first }
    pay!(send!(bill_job!(complete(make(a: 1)))))
    as_business(@business) { deposit.reload.reflect_dispute!(payment.reload, status: "lost", amount_cents: 300_00) }
    t = check!
    assert_equal [ 0, 300_00 ], [ t.deposits.paid, t.deposits.over_applied ]
    as_business(@business) { assert_equal [ "paid", 0 ], [ deposit.reload.status, deposit.balance.cents ] }
    final = send!(bill_job!(complete(make(b: 1))))
    assert_equal [ [ "take_back", deposit.number, 300_00 ] ], credits(final)
    assert_equal 900_00, due(final)
    check!
    settle!
  end

  test "T2: a take-back beside a second deposit's left: the deposit covers it too" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" },
                                      { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ])
    first = send!(deposit!("100"))
    payment = as_business(@business) { first.reload.record_online_payment!(intent_id: "pi_t2", amount_cents: 100_00, currency: "usd").first }
    pay!(send!(bill_job!(complete(make(a: 1)))))
    second = pay!(send!(deposit!("600")))
    refund!(first, payment, 100_00)
    final = bill_job!(complete(make(b: 1)))
    assert_equal [ [ "deposit", second.number, 600_00 ], [ "take_back", first.number, 100_00 ] ], credits(final),
                 "the deposit's cap grows by the take-back, so none of it sits unused"
    assert_equal 100_00, due(final)
    send!(final)
    t = check!
    assert_equal [ 0, 0 ], [ t.deposits.left, t.deposits.over_applied ]
    settle!
  end

  test "S8: paying a work draft on the spot works the other drafts out again" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" },
                                      { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ])
    deposit = pay!(send!(deposit!("300")))
    a = bill_job!(complete(make(a: 1)))
    b = bill_job!(complete(make(b: 1)))
    assert_equal [ [ "deposit", deposit.number, 300_00 ] ], credits(b), "drafts don't count each other"
    pay!(a, 100_00)
    assert_equal "paid", as_business(@business) { a.reload.status }
    assert_empty credits(b), "a paid it on the spot took the deposit"
    assert_equal 600_00, due(b)
    send!(b)
    check!
    settle!
  end

  test "a progress invoice's deposit row is at most Left to bill" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" },
                                      { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ])
    pay!(send!(deposit!("900")))
    job = make(a: 1, b: 1)
    progress = send!(as_business(@business) { WorkBilling.bill_progress!(job.reload, by: @owner, percent: "50") })
    summary = as_business(@business) { progress.reload.progress_summary }
    assert_equal [ 500_00, 900_00, 500_00 ], [ summary[:left].cents, summary[:deposit_paid].cents, summary[:deposit_left].cents ]
    assert_equal [ 400_00, 400_00 ], [ summary[:deposit_spare].cents, deposits.spare ], "the rest is said, not left out"
    assert_includes as_business(@business) { progress.progress_fingerprint }, "spare", "a stored PDF is made again when it changes"
  end

  test "unpaid deposits are flagged when a work draft bills the last of the work" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" } ])
    deposit = send!(deposit!("300"))
    final = bill_quote!
    as_business(@business) do
      assert_equal [ deposit.id ], QuoteDeposits.new(@quote.reload).unpaid_when_last(final.reload).map { _1.invoice.id }
      assert_equal "sent", deposit.reload.status, "never voided on its own"
    end
  end

  test "N1: a partial refund after applying, then the work invoice voided: the deposit doesn't reopen" do
    approved_quote(tax: nil, lines: [ AB.first ])
    deposit = pay!(send!(deposit!("300")))
    final = send!(bill_quote!)
    as_business(@business) { deposit.reload.change_payment!(deposit.payments.sole, by: @owner, reason: "Refunded", amount: "100") }
    as_business(@business) { final.reload.void!(reason: "redo", by: @owner) }
    assert_equal [ "paid", 0 ], balance(deposit), "what was applied stays settled after the void"
    again = bill_quote!
    assert_equal [ [ "deposit", deposit.number, 100_00 ] ], credits(again), "only what's still paid comes off"
    send!(again)
    check!
    settle!
  end

  test "N2b: a full online refund after applying, then the work invoice voided, billed again" do
    approved_quote(tax: nil, lines: [ AB.first ])
    deposit = send!(deposit!("300"))
    payment = pay_online!(deposit, 300_00, "pi_n2b")
    final = send!(bill_quote!)
    refund!(deposit, payment, 300_00)
    as_business(@business) { final.reload.void!(reason: "redo", by: @owner) }
    assert_equal [ "paid", 0 ], balance(deposit)
    again = bill_quote!
    assert_empty unpaid_when_last(again), "nothing asked again on the deposit"
    assert_equal 400_00, due(again)
    send!(again)
    check!
    settle!
  end

  test "N3: partial refunds across two deposits; the reopened rest stops being asked when the work is all billed" do
    approved_quote(tax: nil, lines: AB)
    first = send!(deposit!("200"))
    first_payment = pay_online!(first, 200_00, "pi_n3a")
    second = send!(deposit!("300"))
    second_payment = pay_online!(second, 300_00, "pi_n3b")
    send!(bill_job!(complete(make(a: 1))))
    refund!(first, first_payment, 100_00)
    refund!(second, second_payment, 150_00)
    assert_equal [ "paid", 0 ], balance(first), "all of it came off A: the take-back brings the refund back"
    assert_equal [ "partially_paid", 100_00 ], balance(second), "its unapplied $100 was refunded: asked for again"
    b = bill_job!(complete(make(b: 1)))
    assert_equal [ [ "take_back", first.number, 100_00 ], [ "take_back", second.number, 50_00 ] ], credits(b)
    assert_equal [ [ second.number, 100_00, false ] ], unpaid_when_last(b)
    as_business(@business) { assert QuoteDeposits.new(@quote.reload).releasable?(QuoteDeposits.new(@quote).deposits.last, invoice: b.reload) }
    send!(b)
    assert_equal [ "partially_paid", 100_00 ], balance(second), "the take-back doesn't settle the refunded unapplied part"
    as_business(@business) { second.reload.release!(by: @owner) }
    assert_equal [ "paid", 0 ], balance(second)
    check!
    settle!
  end

  test "N9: one deposit partly applied, refund beyond its unapplied part: paid before the last invoice, it comes off it" do
    approved_quote(tax: nil, lines: [ AB.first.merge("unit_price" => "200"), AB.last.merge("unit_price" => "800") ])
    deposit = send!(deposit!("300"))
    payment = pay_online!(deposit, 300_00, "pi_n9")
    send!(bill_job!(complete(make(a: 1))))
    refund!(deposit, payment, 150_00)
    assert_equal [ "partially_paid", 100_00 ], balance(deposit), "$200 came off A, $50 of it is taken back, $100 is asked again"
    b = bill_job!(complete(make(b: 1)))
    assert_equal [ [ deposit.number, 100_00, false ] ], unpaid_when_last(b)
    pay!(deposit)
    assert_equal [ "paid", 0 ], balance(deposit), "paying the balance shown settles it"
    assert_equal [ [ [ "deposit", deposit.number, 50_00 ] ], 750_00 ], [ credits(b), due(b) ], "the $50 paid beyond what came off A nets against its take-back"
    assert_empty unpaid_when_last(b)
    send!(b)
    check!
    settle!
  end

  test "N9b: the same with the last invoice sent first: Stop asking for the rest, nothing paid twice" do
    approved_quote(tax: nil, lines: [ AB.first.merge("unit_price" => "200"), AB.last.merge("unit_price" => "800") ])
    deposit = send!(deposit!("300"))
    payment = pay_online!(deposit, 300_00, "pi_n9b")
    send!(bill_job!(complete(make(a: 1))))
    refund!(deposit, payment, 150_00)
    b = send!(bill_job!(complete(make(b: 1))))
    assert_equal [ [ "take_back", deposit.number, 50_00 ] ], credits(b)
    assert_equal [ "partially_paid", 100_00 ], balance(deposit)
    as_business(@business) do
      assert QuoteDeposits.new(@quote.reload).releasable?(QuoteDeposits.new(@quote).deposits.sole)
      deposit.reload.release!(by: @owner)
      assert_equal [ "paid", 0, 100_00 ], [ deposit.reload.status, deposit.balance.cents, deposit.deposit_released_cents ]
      assert_equal [ 150_00, 50_00, 100_00 ], [ deposit.amount_paid_cents, deposit.deposit_refunded_applied_cents, deposit.deposit_released_cents ],
                   "its page adds up: $300 = paid + taken off then refunded + no longer asked"
      assert_equal "deposit_released", deposit.events.order(:id).last(2).first.kind
      assert_raises(ArgumentError) { deposit.reload.release!(by: @owner) }
    end
    check!
    settle!
  end

  test "N4: a lost dispute taken back on the final, then won: the unused deposit is refunded and nothing reopens" do
    approved_quote(tax: nil, lines: AB)
    deposit = send!(deposit!("300"))
    payment = pay_online!(deposit, 300_00, "pi_n4")
    pay!(send!(bill_job!(complete(make(a: 1)))))
    as_business(@business) { deposit.reload.reflect_dispute!(payment.reload, status: "lost", amount_cents: 300_00) }
    send!(bill_job!(complete(make(b: 1))))
    settle!
    as_business(@business) { deposit.reload.reflect_dispute!(payment.reload, status: "won", amount_cents: 300_00) }
    assert_equal 300_00, deposits.unused, "won back after the take-back was paid: staff refund it"
    refund!(deposit, payment, 300_00)
    assert_equal [ "paid", 0 ], balance(deposit)
    assert_equal 0, deposits.unused
    settle!
  end

  test "N5: a dispute lost then won before the next invoice" do
    approved_quote(tax: nil, lines: AB)
    deposit = send!(deposit!("300"))
    payment = pay_online!(deposit, 300_00, "pi_n5")
    pay!(send!(bill_job!(complete(make(a: 1)))))
    as_business(@business) { deposit.reload.reflect_dispute!(payment.reload, status: "lost", amount_cents: 300_00) }
    draft = bill_job!(complete(make(b: 1)))
    assert_equal [ [ "take_back", deposit.number, 300_00 ] ], credits(draft)
    as_business(@business) { deposit.reload.reflect_dispute!(payment.reload, status: "won", amount_cents: 300_00) }
    assert_empty credits(draft)
    send!(draft)
    check!
    settle!
  end

  test "N6: a refund recorded by mistake can be put back" do
    approved_quote(tax: nil, lines: [ AB.first ])
    deposit = pay!(send!(deposit!("300")))
    send!(bill_quote!)
    as_business(@business) do
      deposit.reload.change_payment!(deposit.payments.sole, by: @owner, reason: "Refunded", amount: "100")
      payment = deposit.reload.change_payment!(deposit.payments.sole, by: @owner, reason: "Not refunded after all", amount: "300")
      assert_empty payment.errors.full_messages
      assert_equal 300_00, deposit.reload.amount_paid_cents
      too_much = deposit.reload.change_payment!(deposit.payments.sole, by: @owner, reason: "Typo", amount: "301")
      assert_match "more than the balance ($300.00)", too_much.errors.full_messages.to_sentence
    end
    check!
    settle!
  end

  test "N7: a work invoice revised, sent, then voided while revising frees the deposit again" do
    approved_quote(tax: nil, lines: [ AB.first ])
    deposit = pay!(send!(deposit!("300")))
    final = send!(bill_quote!)
    as_business(@business) do
      final.reload.revise!(by: @owner)
      final.reload.set_discount("amount", "50")
      final.save!
    end
    send!(final)
    assert_equal 50_00, due(final)
    as_business(@business) { final.reload.revise!(by: @owner); final.reload.void!(reason: "Redo", by: @owner) }
    assert_equal [ 300_00, "paid", 0 ], [ deposits.left, *balance(deposit) ]
    send!(bill_quote!)
    check!
    settle!
  end

  test "X10: a full refund after applying, then the work invoice voided: paying the balance shown settles the deposit" do
    approved_quote(tax: nil, lines: AB)
    deposit = send!(deposit!("500"))
    payment = pay_online!(deposit, 500_00, "pi_x10")
    a = send!(bill_job!(complete(make(a: 1))))
    refund!(deposit, payment, 500_00)
    as_business(@business) { a.reload.void!(reason: "Redo", by: @owner) }
    as_business(@business) do
      deposit.reload
      assert_equal [ 100_00, 0, 400_00, 0 ], [ deposit.balance.cents, deposit.deposit_refunded_applied_cents, deposit.deposit_released_cents, deposit.amount_paid_cents ],
                   "the $400 refunded after it came off A isn't asked again; nothing is shown as still taken off a void invoice"
      assert deposit.events.exists?(kind: "deposit_released")
    end
    pay!(deposit)
    assert_equal [ "paid", 0 ], balance(deposit), "paying the balance shown settles it"
    send!(bill_job!(as_business(@business) { Job.where(quote_id: @quote.id).order(:id).first }))
    send!(bill_job!(complete(make(b: 1))))
    check!
    settle!
  end

  test "X4: two deposits, a refund and a lost dispute after applying, the work invoice voided and billed again" do
    approved_quote(tax: nil, lines: AB)
    first = send!(deposit!("200"))
    first_payment = pay_online!(first, 200_00, "pi_x4a")
    second = send!(deposit!("300"))
    second_payment = pay_online!(second, 300_00, "pi_x4b")
    a = send!(bill_job!(complete(make(a: 1))))
    as_business(@business) { second.reload.reflect_dispute!(second_payment.reload, status: "lost", amount_cents: 300_00) }
    refund!(first, first_payment, 50_00)
    as_business(@business) { a.reload.void!(reason: "Redo", by: @owner) }
    as_business(@business) do
      assert_equal [ 150_00, 0, 50_00, 0 ], [ first.reload.amount_paid_cents, first.balance.cents, first.deposit_released_cents, first.deposit_refunded_applied_cents ]
      assert_equal [ 0, 100_00, 200_00 ], [ second.reload.amount_paid_cents, second.balance.cents, second.deposit_released_cents ],
                   "the $200 lost after it came off A isn't asked again; the $100 never applied is"
    end
    again = send!(bill_job!(as_business(@business) { Job.where(quote_id: @quote.id).order(:id).first }))
    assert_equal [ [ "deposit", first.number, 150_00 ] ], credits(again)
    b = bill_job!(complete(make(b: 1)))
    assert_equal [ [ second.number, 100_00, true ] ], unpaid_when_last(b), "the last invoice warns; nothing is left paid of it, so it can be voided"
    send!(b)
    as_business(@business) { second.reload.void!(reason: "Not needed: the work is billed in full", by: @owner) }
    check!
    settle!
  end

  test "X2: paying a refunded deposit's balance before the next invoice lowers it, through a void and a rebill" do
    approved_quote(tax: nil, lines: AB)
    deposit = send!(deposit!("500"))
    payment = pay_online!(deposit, 500_00, "pi_x2")
    send!(bill_job!(complete(make(a: 1))))
    refund!(deposit, payment, 300_00)
    assert_equal [ "partially_paid", 100_00 ], balance(deposit), "$200 of the refund came off A (taken back), $100 never did"
    b = bill_job!(complete(make(b: 1)))
    pay!(deposit)
    assert_equal [ "paid", 0 ], balance(deposit)
    assert_equal [ [ "take_back", deposit.number, 100_00 ] ], credits(b), "the payment covers half of what came off A"
    send!(b)
    as_business(@business) { b.reload.void!(reason: "Redo", by: @owner) }
    assert_equal [ "paid", 0 ], balance(deposit)
    send!(bill_quote!)
    check!
    settle!
  end

  test "X7: Stop asking for the rest is refused while work is still to bill" do
    approved_quote(tax: nil, lines: AB)
    deposit = pay!(send!(deposit!("300")), 100_00)
    error = assert_raises(ArgumentError) { as_business(@business) { deposit.reload.release!(by: @owner) } }
    assert_equal "#{@quote.number} still has work to bill: what's paid of #{deposit.number} comes off it.", error.message
    assert_equal [ "partially_paid", 200_00 ], balance(deposit)
  end

  test "another business's deposits aren't seen" do
    approved_quote(tax: nil)
    send!(deposit!("100"))
    as_business(businesses(:two)) { assert_equal 0, Invoice.where(kind: "deposit").count }
  end
end
