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
  def room = as_business(@business) { QuoteDeposits.new(@quote.reload).room_cents }
  def due(invoice) = as_business(@business) { invoice.reload.total_cents }
  def credits(invoice) = as_business(@business) { invoice.reload.credits.select(&:after_tax?).map { [ _1.kind, _1.source_invoice.number, _1.amount_cents ] } }

  # Once everything is billed and the client pays every invoice still owed, what they paid in all
  # (refunds and lost disputes out) is the work's total: nothing twice, nothing missing.
  def settle!(message = "everything paid: net paid = the work's total")
    as_business(@business) do
      Invoice.where(client_id: @quote.client_id, status: Invoice::OUTSTANDING).order(:id).each do |invoice|
        invoice.record_payment!(by: @owner, amount: invoice.balance.to_s, received_on: @business.today, payment_method: "cash") if invoice.balance.positive?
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
    assert_equal "A deposit on #{@quote.number} can be at most $1,700.00: what's still expected, less deposits not yet applied.", error.message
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

    as_business(@business) { deposit.reload.reflect_refund!(payment.reload, refunded_cents: 100_00) }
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

  # JOB-10 (#575) isn't merged: a stand-in for its `quote.series` (JobSeries#planned_count, nil with no
  # end) and SeriesProgress#totals.still_expected.
  test "JOB-10 seam: a series' still expected is the occurrences left, or the first one with no end" do
    approved_quote(tax: nil) # $1,700 per occurrence
    as_business(@business) do
      quote = @quote.reload
      quote.define_singleton_method(:recurring?) { true }
      series = Struct.new(:planned_count).new(12)
      quote.define_singleton_method(:series) { series }
      deposits = QuoteDeposits.new(quote)
      deposits.define_singleton_method(:series_progress) { |_| Struct.new(:totals).new(Struct.new(:still_expected).new(5_100_00)) }
      assert_equal 5_100_00, deposits.room_cents
      series.planned_count = nil
      assert_equal 1_700_00, QuoteDeposits.new(quote).room_cents, "no end: the first occurrence"
    end
  end

  test "R1: a refund after applying, taken back on the next invoice, is paid once" do
    approved_quote(tax: nil, lines: [ { "key" => "a", "name" => "Phase A", "quantity" => "1", "unit_price" => "400" },
                                      { "key" => "b", "name" => "Phase B", "quantity" => "1", "unit_price" => "600" } ])
    deposit = send!(deposit!("300"))
    payment = as_business(@business) { deposit.reload.record_online_payment!(intent_id: "pi_r1", amount_cents: 300_00, currency: "usd").first }
    pay!(send!(bill_job!(complete(make(a: 1)))))
    draft = bill_job!(complete(make(b: 1)))
    as_business(@business) { deposit.reload.reflect_refund!(payment.reload, refunded_cents: 100_00) }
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
    as_business(@business) { first.reload.reflect_refund!(payment.reload, refunded_cents: 100_00) }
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

  test "another business's deposits aren't seen" do
    approved_quote(tax: nil)
    send!(deposit!("100"))
    as_business(businesses(:two)) { assert_equal 0, Invoice.where(kind: "deposit").count }
  end
end
