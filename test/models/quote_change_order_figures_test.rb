require "test_helper"

# QTE-10 (#576 review): the figures stay one after changes meet progress and final invoices,
# reopened jobs, kept prices, overruns and direct bills. Each case ends with no "changes" row and,
# once everything is billed, at $0, with billed equal to what was approved. Every test ends
# reconciled (JOB-09).
class QuoteChangeOrderFiguresTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    as_business(@business) { @business.update!(auto_create_jobs: false, quote_expiry_days: 30) }
  end

  teardown { assert_empty as_business(@business) { JobClaim.unreconciled_lines.pluck(:id) }, "claimed = the sum of live claims" }

  def approved_quote(tax: 10, discount: nil, lines: nil)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "email", value: "pat@example.com" } ],
                              properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.tax_rate_list = tax ? [ Pricing::TaxRate.new(name: "State", percent: tax) ] : []
      quote.set_discount(*discount) if discount
      quote.sync_line_items(lines || [ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100" },
                                       { "key" => "g", "name" => "Gutters", "quantity" => "1", "unit_price" => "200" } ])
      quote.save!
      quote.mark_sent!(by: @owner, channel: "link")
      quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
      quote.reload
    end
  end
  def line(key) = as_business(@business) { @quote.line_items.find_by!(key:).reload }
  def make(**q) = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: q.to_h { [ line(_1.to_s).id, _2.to_s ] }) }
  def complete(job, done = {})
    as_business(@business) { job.reload.complete!(by: @owner, done: done.to_h { |n, q| [ job.line_items.find_by!(name: n).id, q.to_s ] }) }
    job
  end
  def send!(inv) = as_business(@business) { inv.reload.mark_sent!(by: @owner, channel: "link") && inv.reload }
  def totals = as_business(@business) { @quote.reload.progress.totals }
  def link = @link ||= as_business(@business) { @quote.reload.client_link! }
  def change(edits = {}, added: [], quote_discount: nil, kind: "change", job: nil)
    as_business(@business) do
      order = QuoteChangeOrder.start!(@quote.reload, by: @owner, kind:, job:)
      rows = order.current_line_items.map do |item|
        { "key" => item.key, "name" => item.name, "quantity" => item.quantity_for_form, "unit_price" => item.unit_price.to_s,
          "taxable" => item.taxable ? "1" : "0", "discount_kind" => item.discount_kind.to_s, "discount_value" => item.discount_value.to_s }.merge(edits.fetch(item.key, {}))
      end
      order.assign_rows(rows + added.map { { "key" => SecureRandom.uuid, "taxable" => "1" }.merge(_1) })
      order.set_discount(*quote_discount) if quote_discount
      order.save!
      order.reload.tap { _1.line_items.load }
    end
  end
  def approve!(order)
    as_business(@business) do
      order.reload.mark_sent!(by: @owner, channel: "link") if order.draft?
      order.reload.record_response!(:approve, link:, version: order.reload.lock_version, signer_name: "Pat Lee", terms_accepted: "1", ip_address: "203.0.113.9")
    end
  end
  def reduce!(order) = as_business(@business) { order.reload.apply_reduction!(by: @owner) }
  # QTE-09's rows add up, nothing reads as work added, and Still expected is a progress invoice's
  # Left to bill.
  def assert_one_figure(message)
    as_business(@business) do
      quote = @quote.reload
      sums = quote.progress.totals
      assert_equal 0, sums.changes, "#{message}: changes"
      assert_equal sums.still_expected, sums.approved + sums.added - sums.not_going_ahead - sums.shortfall - sums.billed - sums.extra_discount, message
      assert_equal sums.still_expected, quote.progress.forward_cents, "#{message}: Left to bill"
      sums
    end
  end

  def assert_fully_billed(message = "fully billed")
    sums = assert_one_figure(message)
    assert_equal 0, sums.still_expected, "#{message}: ends at $0"
    assert_equal sums.approved - sums.not_going_ahead - sums.shortfall - sums.extra_discount, sums.billed, "#{message}: billed is what was approved"
  end


  test "S1 mixed tax, a percent quote discount, a raise and a cut around completed, billed and progress-billed work" do
    approved_quote(discount: [ "percent", "10" ], lines: [ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100", "taxable" => "1" },
                                                         { "key" => "g", "name" => "Gutters", "quantity" => "3", "unit_price" => "200", "taxable" => "0" } ])
    j1 = complete(make(t: 4, g: 1))
    send!(as_business(@business) { WorkBilling.bill_job!(j1.reload, by: @owner, discount: "all") })
    assert_one_figure("first job billed")
    raise_order = change({ "t" => { "unit_price" => "120" }, "g" => { "unit_price" => "250" } })
    signed = as_business(@business) { raise_order.total_change_cents }
    before = totals.approved
    approve!(raise_order)
    assert_equal signed, totals.approved - before, "what the client signed is what applied"
    assert_one_figure("after the raise")
    j2 = make(t: 6, g: 2)
    send!(as_business(@business) { WorkBilling.bill_progress!(j2.reload, by: @owner, percent: "50") })
    assert_one_figure("progress")
    reduce!(change({ "t" => { "unit_price" => "110" } }))
    assert_one_figure("after the cut")
    complete(j2)
    send!(as_business(@business) { WorkBilling.bill_job!(j2.reload, by: @owner, discount: "all") })
    assert_fully_billed
  end

  test "S2 not going ahead, a reduction, then an overrun" do
    approved_quote(discount: [ "amount", "100" ])
    as_business(@business) { @quote.reload.drop_work!("t", quantity: "2", note: nil, by: @owner) }
    reduce!(change({ "t" => { "unit_price" => "90" } }))
    assert_one_figure("lowered")
    j = make(t: 8, g: 1)
    as_business(@business) { j.reload.complete!(by: @owner, done: { j.line_items.find_by!(name: "Tree removal").id => "9" }) }
    order = as_business(@business) { @quote.reload.waiting_change_order }
    assert_equal [ "Tree removal: 10 to 11" ], as_business(@business) { order.summary }
    approve!(order)
    assert_one_figure("overrun approved")
    send!(as_business(@business) { WorkBilling.bill_job!(j.reload, by: @owner, discount: "all") })
    assert_fully_billed
  end

  test "S3 a reduction below what a job booked meanwhile, or below progress on a job's line, is refused" do
    approved_quote
    order = change({ "t" => { "quantity" => "6" } })
    make(t: 8)
    assert_match "can't go below 8", assert_raises(QuoteChangeOrder::Refused) { reduce!(order) }.message
    j = make(g: 1)
    send!(as_business(@business) { WorkBilling.bill_progress!(j.reload, by: @owner) })
    as_business(@business) { order.reload.destroy! }
    cut = change({ "g" => { "unit_price" => "50" } })
    assert_match "billed for more than it would then be worth", as_business(@business) { cut.problems }.join, "shown in the builder"
    assert_match "billed for more than it would then be worth", assert_raises(QuoteChangeOrder::Refused) { reduce!(cut) }.message
  end

  test "S4 a raise with a draft final invoice, then a cut refused by a progress draft" do
    approved_quote(tax: nil)
    j = complete(make(t: 4))
    draft = as_business(@business) { Invoice.from_job!(j.reload, by: @owner) }
    approve!(change({ "t" => { "unit_price" => "120" } }))
    send!(draft)
    assert_one_figure("draft sent")
    open = make(t: 6, g: 1)
    pdraft = as_business(@business) { WorkBilling.bill_progress!(open.reload, by: @owner) }
    assert_raises(QuoteChangeOrder::Refused) { reduce!(change({ "t" => { "unit_price" => "50" } })) }
    send!(pdraft)
    complete(open)
    send!(as_business(@business) { WorkBilling.bill_job!(open.reload, by: @owner) })
    assert_fully_billed
  end

  test "X3 a new price for a line all held by a direct bill is refused: it couldn't change what the client pays" do
    approved_quote(tax: nil)
    inv = as_business(@business) { Invoice.from_quote!(@quote.reload, by: @owner) }
    order = change({ "t" => { "unit_price" => "120" } })
    assert_match "all of it is done or billed", as_business(@business) { order.problems }.join
    assert_raises(QuoteChangeOrder::Refused) { as_business(@business) { order.reload.mark_sent!(by: @owner, channel: "link") } }
    as_business(@business) { order.reload.destroy! }
    send!(inv)
    assert_fully_billed
  end

  test "S5 a job reopened between two price changes bills at the price Approved counts" do
    approved_quote(tax: nil)
    j = complete(make(t: 4))
    approve!(change({ "t" => { "unit_price" => "120" } }))
    as_business(@business) { j.reload.reopen! }
    assert_one_figure("reopened: its line still carries $100")
    approve!(change({ "t" => { "unit_price" => "130" } }))
    assert_equal 130_00, as_business(@business) { j.reload.line_items.sole.unit_price_cents }
    assert_nil as_business(@business) { JobClaim.find_by!(job: j).kept_unit_price_cents }, "repriced: nothing kept"
    assert_one_figure("raised again")
    complete(j)
    send!(as_business(@business) { WorkBilling.bill_job!(j.reload, by: @owner) })
    rest = complete(make(t: 6, g: 1))
    send!(as_business(@business) { WorkBilling.bill_job!(rest.reload, by: @owner) })
    assert_fully_billed
    assert_equal 10 * 130_00 + 200_00, totals.approved
  end

  test "S6 overrun on a completed job whose share kept an older price is billed at the current price" do
    approved_quote(tax: nil)
    j = complete(make(t: 4))
    approve!(change({ "t" => { "unit_price" => "120" } }))
    before = totals.approved
    order = as_business(@business) { QuoteChangeOrder.start!(@quote.reload, by: @owner, kind: "work_done", job: j) }
    as_business(@business) do
      order.assign_rows(order.current_line_items.map { { "key" => _1.key, "quantity" => (_1.key == "t" ? "11" : _1.quantity_for_form), "unit_price" => _1.unit_price.to_s } })
      order.save!
    end
    assert_equal 120_00, as_business(@business) { order.reload.total_change_cents }
    approve!(order)
    assert_equal 120_00, totals.approved - before, "the client signed $120.00 and that's what applies"
    assert_equal [ 4 ], as_business(@business) { j.reload.line_items.map { _1.quantity.to_i } }, "the job's share keeps its price; the extra is apart"
    extra = as_business(@business) { Invoice.where(quote_id: @quote.id, status: "draft").sole }
    assert_equal 120_00, extra.total_cents
    assert_one_figure("overrun approved")
    send!(as_business(@business) { WorkBilling.bill_job!(j.reload, by: @owner) })
    send!(extra)
    rest = complete(make(t: 6, g: 1))
    send!(as_business(@business) { WorkBilling.bill_job!(rest.reload, by: @owner) })
    assert_fully_billed
  end

  test "S7 an overrun typed while another change order waits is kept, said, and offered later" do
    approved_quote(tax: nil)
    other = change({ "g" => { "quantity" => "2" } })
    as_business(@business) { other.mark_sent!(by: @owner, channel: "link") }
    j = make(t: 10)
    as_business(@business) { j.reload.complete!(by: @owner, done: { j.line_items.sole.id => "12" }) }
    assert_match "one change order waits at a time", j.work_done_refusal
    as_business(@business) { other.reload.withdraw!(by: @owner) }
    found = as_business(@business) { QuoteChangeOrder.work_done_for(j.reload, asked_again: true) }
    assert_equal({ "Tree removal" => 2 }, found.raises.to_h { [ _1.name, _2.to_i ] })
    order = as_business(@business) { QuoteChangeOrder.draft_work_done!(j.reload, by: @owner, asked_again: true) }
    approve!(order)
    assert_equal 12, as_business(@business) { j.reload.line_items.sole.quantity.to_i }
    assert_empty as_business(@business) { QuoteChangeOrder.work_done_for(j.reload, asked_again: true).raises }, "answered"
    send!(as_business(@business) { WorkBilling.bill_job!(j.reload, by: @owner) })
    rest = complete(make(g: 1))
    send!(as_business(@business) { WorkBilling.bill_job!(rest.reload, by: @owner) })
    assert_fully_billed
  end

  test "X2 completing a job while a Change quote draft is open keeps the overrun too" do
    approved_quote(tax: nil)
    draft = change({ "g" => { "unit_price" => "150" } })
    j = make(t: 10)
    as_business(@business) { j.reload.complete!(by: @owner, done: { j.line_items.sole.id => "12" }) }
    assert_match "still a draft", j.work_done_refusal
    as_business(@business) { draft.reload.destroy! }
    assert_equal 1, as_business(@business) { QuoteChangeOrder.work_done_for(j.reload, asked_again: true).raises.size }
  end

  test "S8 filling the overrun change order again reads it fresh under the quote's lock" do
    approved_quote(tax: nil)
    j = make(t: 10)
    as_business(@business) { j.reload.log_work!(user: @owner, by: @owner, totals: { j.line_items.sole.id => "11" }) }
    order = as_business(@business) { @quote.reload.waiting_change_order }
    stale = as_business(@business) { QuoteChangeOrder.find(order.id).tap { _1.line_items.load } }
    as_business(@business) { j.reload.log_work!(user: @owner, by: @owner, totals: { j.line_items.sole.id => "12" }) }
    again = as_business(@business) { QuoteChangeOrder.draft_work_done!(j.reload, by: @owner) }
    assert_equal order, again
    assert_equal 12, as_business(@business) { again.reload.line_items.find_by!(key: "t").quantity.to_i }
    assert_nothing_raised { as_business(@business) { QuoteChangeOrder.draft_work_done!(j.reload, by: @owner) } }
    assert stale.lock_version < again.lock_version
  end

  test "S9 a cut below quote-level progress is refused in the builder, at send and at apply" do
    approved_quote(tax: nil)
    send!(as_business(@business) { WorkBilling.bill_progress!(@quote.reload, by: @owner) })
    cut = change({ "t" => { "unit_price" => "50" } })
    assert_match "already billed for more", as_business(@business) { cut.problems }.join
    assert_raises(QuoteChangeOrder::Refused) { reduce!(cut) }
    as_business(@business) { cut.reload.destroy! }
    mixed = change({ "t" => { "unit_price" => "50" } }, added: [ { "name" => "Hedge", "quantity" => "1", "unit_price" => "40" } ])
    assert_raises(QuoteChangeOrder::Refused) { as_business(@business) { mixed.reload.mark_sent!(by: @owner, channel: "link") } }
    as_business(@business) { mixed.reload.destroy! }
    j = complete(make(t: 10, g: 1))
    send!(as_business(@business) { WorkBilling.bill_job!(j.reload, by: @owner) })
    assert_fully_billed
  end

  test "S10 bigger and smaller discounts, a raise and an overrun, with progress and finals" do
    approved_quote(discount: [ "percent", "10" ], lines: [ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100", "discount_kind" => "amount", "discount_value" => "50" },
                                                         { "key" => "g", "name" => "Gutters", "quantity" => "3", "unit_price" => "200", "taxable" => "0" } ])
    j1 = complete(make(t: 4, g: 1))
    send!(as_business(@business) { WorkBilling.bill_job!(j1.reload, by: @owner, discount: "all") })
    send!(as_business(@business) { WorkBilling.bill_progress!(@quote.reload, by: @owner, percent: "40") })
    assert_one_figure("billed and progress")
    reduce!(change({ "t" => { "discount_value" => "80" } }, quote_discount: [ "percent", "15" ]))
    assert_one_figure("bigger discounts")
    approve!(change({ "g" => { "unit_price" => "260" } }, quote_discount: [ "percent", "5" ]))
    assert_one_figure("a smaller discount and a raise")
    j2 = complete(make(t: 6, g: 2), "Tree removal" => 7)
    approve!(as_business(@business) { @quote.reload.waiting_change_order })
    assert_one_figure("overrun approved")
    send!(as_business(@business) { WorkBilling.bill_job!(j2.reload, by: @owner, discount: "all") })
    assert_fully_billed
  end

  test "X1 extra found after a billed job: billed on its own invoice once, never taken by another job" do
    approved_quote(tax: nil)
    job = complete(make(t: 10, g: 1))
    send!(as_business(@business) { Invoice.from_job!(job.reload, by: @owner) })
    order = as_business(@business) { QuoteChangeOrder.start!(@quote.reload, by: @owner, kind: "work_done", job:) }
    as_business(@business) do
      order.assign_rows(order.current_line_items.map { { "key" => _1.key, "quantity" => (_1.key == "t" ? "11" : _1.quantity_for_form), "unit_price" => _1.unit_price.to_s } })
      order.save!
    end
    approve!(order.reload)
    assert_equal 0, line("t").to_do_quantity, "the extra's own invoice holds it"
    assert_raises(QuoteWork::Refused) { make(t: 1) }
    send!(as_business(@business) { Invoice.where(quote_id: @quote.id, status: "draft").sole })
    assert_fully_billed
  end

  test "an archived quote has no change orders, not even for work done" do
    approved_quote(tax: nil)
    j = complete(make(t: 10))
    as_business(@business) { @quote.archive!(by: @owner) }
    assert_match "archive", assert_raises(QuoteChangeOrder::Refused) { as_business(@business) { QuoteChangeOrder.start!(@quote.reload, by: @owner, kind: "work_done", job: j) } }.message
  end

  test "a recurring quote's jobs never show an overrun" do
    approved_quote(tax: nil)
    j = make(t: 10)
    as_business(@business) { j.reload.log_work!(user: @owner, by: @owner, totals: { j.line_items.sole.id => "12" }) }
    as_business(@business) { QuoteChangeOrder.where(quote_id: @quote.id).destroy_all }
    Quote.class_eval { alias_method :__recurring, :recurring?; define_method(:recurring?) { true } }
    assert_predicate as_business(@business) { QuoteChangeOrder.work_done_for(j.reload) }, :empty?
    assert_nil as_business(@business) { j.reload.offer_work_done!(by: @owner) }
  ensure
    Quote.class_eval { alias_method :recurring?, :__recurring; remove_method :__recurring } if Quote.method_defined?(:__recurring)
  end

  test "staff mark a change approved only when the business allows it" do
    approved_quote(tax: nil)
    order = change({ "t" => { "quantity" => "12" } })
    as_business(@business) { order.mark_sent!(by: @owner, channel: "link") }
    assert_raises(QuoteChangeOrder::NotOpen) { as_business(@business) { order.reload.record_response!(:approve, by: @owner, signer_name: "Pat", message: "Phone") } }
    as_business(@business) { @business.update!(staff_approve_change_orders: true) }
    error = assert_raises(ActiveRecord::RecordInvalid) { as_business(@business) { order.reload.record_response!(:approve, by: @owner, signer_name: "Pat", message: "") } }
    assert_match "how the client approved", error.message
    response = as_business(@business) { order.reload.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "Agreed by phone") }
    assert_equal [ @owner.id, true ], [ response.recorded_by_id, response.signature_valid? ]
    assert_equal 12, line("t").quantity.to_i
  end

  test "R1 a reopened job with a kept price and progress billed, then a new price: signed is applied" do
    approved_quote(tax: nil)
    j = complete(make(t: 4))
    approve!(change({ "t" => { "unit_price" => "120" } }))
    as_business(@business) { j.reload.reopen! }
    send!(as_business(@business) { WorkBilling.bill_progress!(j.reload, by: @owner, percent: "50") })
    order = change({ "t" => { "unit_price" => "130" } })
    signed = as_business(@business) { order.total_change_cents }
    before = totals.approved
    approve!(order)
    assert_equal signed, totals.approved - before
    assert_one_figure("R1")
  end

  test "R2 an open job with progress on its line, then a cut: signed is applied and it bills to $0" do
    approved_quote(tax: nil)
    j = make(t: 6)
    send!(as_business(@business) { WorkBilling.bill_progress!(j.reload, by: @owner, percent: "20") })
    order = change({ "t" => { "unit_price" => "90" } })
    signed = as_business(@business) { order.total_change_cents }
    before = totals.approved
    reduce!(order)
    assert_equal signed, totals.approved - before
    assert_one_figure("R2")
    complete(j)
    send!(as_business(@business) { WorkBilling.bill_job!(j.reload, by: @owner) })
    rest = complete(make(t: 4, g: 1))
    send!(as_business(@business) { WorkBilling.bill_job!(rest.reload, by: @owner) })
    assert_fully_billed("R2")
  end

  test "R3 a larger quote discount below quote-level progress already billed is refused in the builder, at send and at apply" do
    approved_quote(tax: nil)
    send!(as_business(@business) { WorkBilling.bill_progress!(@quote.reload, by: @owner, percent: "100") })
    cut = change({}, quote_discount: [ "percent", "50" ])
    assert_match "already billed $1,200.00 before tax", as_business(@business) { cut.problems }.join
    assert_raises(QuoteChangeOrder::Refused) { reduce!(cut) }
    as_business(@business) { cut.reload.destroy! }
    mixed = change({}, added: [ { "name" => "Hedge", "quantity" => "1", "unit_price" => "10" } ], quote_discount: [ "percent", "50" ])
    assert_raises(QuoteChangeOrder::Refused) { as_business(@business) { mixed.reload.mark_sent!(by: @owner, channel: "link") } }
    as_business(@business) { mixed.reload.destroy! }
    assert_one_figure("R3: nothing applied")
    as_business(@business) { @quote.update_columns(prices_include_tax: true) }
    taxed = change({}, quote_discount: [ "percent", "50" ])
    assert_match(/already billed \$1,200\.00, more than/, as_business(@business) { taxed.problems }.join, "tax-included figures aren't \"before tax\"")
  end

  test "R4 a fixed quote discount larger than what's left after a final bill is refused" do
    approved_quote(tax: nil)
    j = complete(make(t: 10))
    send!(as_business(@business) { WorkBilling.bill_job!(j.reload, by: @owner) })
    cut = change({}, quote_discount: [ "amount", "1100" ])
    assert_match "already billed $1,000.00 before tax", as_business(@business) { cut.problems }.join
    assert_raises(QuoteChangeOrder::Refused) { reduce!(cut) }
    as_business(@business) { cut.reload.destroy! }
    ok = change({}, quote_discount: [ "amount", "150" ])
    assert_empty as_business(@business) { ok.problems }, "the gutters still to bill can take $150 off"
    reduce!(ok)
    rest = complete(make(g: 1))
    send!(as_business(@business) { WorkBilling.bill_job!(rest.reload, by: @owner, discount: "all") })
    assert_fully_billed("R4")
  end

  test "R5 an overrun typed again after a reopen is offered once and answered" do
    approved_quote(tax: nil)
    j = make(t: 10)
    as_business(@business) { j.reload.complete!(by: @owner, done: { j.line_items.sole.id => "12" }) }
    as_business(@business) { @quote.reload.waiting_change_order.destroy! }
    as_business(@business) { j.reload.reopen! }
    as_business(@business) { j.reload.complete!(by: @owner, done: { j.line_items.sole.id => "12" }) }
    assert_equal({ "Tree removal" => 2 }, as_business(@business) { QuoteChangeOrder.work_done_for(j.reload, asked_again: true).raises.to_h { [ _1.name, _2.to_i ] } })
    approve!(as_business(@business) { @quote.reload.waiting_change_order })
    assert_equal [ 12, 12 ], [ line("t").quantity.to_i, as_business(@business) { j.reload.line_items.sole.quantity.to_i } ]
    assert_empty as_business(@business) { QuoteChangeOrder.work_done_for(j.reload, asked_again: true).raises }
  end

  test "PAY-07: a cut can't leave paid deposit money worth more than what's still expected" do
    approved_quote(tax: nil)
    deposit = as_business(@business) { QuoteDeposits.take!(@quote.reload, kind: "amount", value: "1000", by: @owner) }
    send!(deposit)
    as_business(@business) { deposit.reload.record_payment!(by: @owner, amount: "1000.00", received_on: @business.today, payment_method: "cash") }

    cut = change({ "t" => { "unit_price" => "50" } })
    assert_match(/paid \$1,000\.00 in deposits not yet taken off an invoice, more than the quote would still expect \(\$700\.00\)/,
                 as_business(@business) { cut.problems }.join)
    as_business(@business) { cut.destroy! }

    smaller = change({ "t" => { "unit_price" => "90" } })
    assert_empty as_business(@business) { smaller.problems }, "$1,100 still covers the $1,000 deposit"
  end
end
