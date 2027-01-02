require "test_helper"

# The whole money flow, walked at random: a request becomes a quote, the client approves it, and then
# deposits, jobs, change orders, "Billed as used" services, progress invoices, final invoices and
# payments come in any order, until everything is done, billed and paid. After every step the books
# must balance, to the cent. PAY-08's own randomized test (progress_billing_test.rb) goes deeper into
# one part of this: progress, credits and the quote's discount.
#
# CI walks a few with a fixed seed. The Money checks workflow (.github/workflows/money.yml) walks
# thousands with new ones, and prints the seed. To replay a failure:
#   MONEY_SEED=123 MONEY_SCENARIOS=50 bin/rails test test/models/money_flow_test.rb
class MoneyFlowTest < ActiveSupport::TestCase
  # What the app may refuse to do at a given moment (a deposit over the cap, a cut below what's
  # billed). The step is skipped; the books must balance all the same.
  REFUSALS = [ InvoiceRefunds::Refused, WorkBilling::Refused, QuoteChangeOrder::Refused, QuoteDeposits::Refused, QuoteWork::Refused, Quote::WorkRefused ].freeze
  # What rounding may leave between figures worked out apart: a cent per tax rate, and per line.
  CENTS = 3
  STEPS = %i[take_deposit pay_something book_job bill_progress raise_quote lower_quote add_to_quote use_as_used finish_job drop_work cancel_job refund_something change_refund refund_fails].freeze

  setup do
    @business = businesses(:one)
    @owner = users(:one)
    as_business(@business) { @business.update!(auto_create_jobs: false, quote_expiry_days: 30) }
  end

  test "randomized: from request to last payment, the client pays the work's value, once" do
    seed = Integer(ENV.fetch("MONEY_SEED", 20261227))
    @done = Hash.new(0)
    @refused = Hash.new(0)
    @advice = Hash.new(0)
    failures = []
    scenarios = Integer(ENV.fetch("MONEY_SCENARIOS", 16))
    assert_includes 0...scenarios, Integer(ENV["MONEY_ONLY"]), "MONEY_ONLY is past MONEY_SCENARIOS" if ENV["MONEY_ONLY"].present?
    scenarios.times do |n|
      @rng = Random.new(seed * 1_000_003 + n) # each scenario on its own, so one can be replayed alone
      next if ENV["MONEY_ONLY"].present? && Integer(ENV["MONEY_ONLY"]) != n

      @log = [ "seed #{seed}, scenario #{n}" ]
      as_business(@business) do
        ActiveRecord::Base.transaction(requires_new: true) do
          walk
          raise ActiveRecord::Rollback # the next starts clean
        end
      end
    rescue Minitest::Assertion, StandardError => error # walk on: the report says how many, and which
      where = Array(error.backtrace).grep(%r{\A(?:#{Regexp.escape(Rails.root.to_s)}/)?(?:app|test/models/money_flow)}).first(4).map { _1.delete_prefix("#{Rails.root}/") }
      failures << [ n, "#{error.class}: #{error.message}\n  at #{where.join("\n     ")}\n  #{@log.join("\n  ")}\n  Replay: MONEY_SEED=#{seed} MONEY_SCENARIOS=#{n + 1} MONEY_ONLY=#{n} bin/rails test test/models/money_flow_test.rb" ]
    end
    assert_empty failures.map(&:first), "#{failures.size} scenarios failed. The first #{[ failures.size, 5 ].min}:\n\n#{failures.first(5).map(&:last).join("\n\n")}\n\n"
    next if ENV["MONEY_ONLY"].present?

    puts "Money flow: done #{@done.sort.to_h}, refused #{@refused.sort.to_h}, owed to the client: #{@advice}" if ENV["MONEY_SCENARIOS"]
    STEPS.each { |step| assert_operator @done[step], :>, 0, "#{step} never happened: the walk doesn't test it" }
  end

  private

  def walk
    start_quote
    balanced!
    try(:book_job) if chance(0.6) # work under way from the start: more happens on a job than before one
    @rng.rand(6..15).times do
      STEPS.shuffle(random: @rng).find { try(_1) } # the first that has something to do
      balanced!
    end
    finish
  end

  # False when there's nothing to do (no job open, nothing owed).
  def try(step)
    ActiveRecord::Base.transaction(requires_new: true) do # a refusal undoes the whole step, as a request's would
      @log << step.to_s
      if send(step) == :nothing
        @log.pop
        false
      else
        @done[step] += 1
      end
    end
  rescue *REFUSALS => error
    @refused[step] += 1
    @log << "  refused: #{error.message}"
    true
  end

  # --- The steps -------------------------------------------------------------------------------------

  def start_quote
    @as_used = @billing_begun = @changed_since = nil
    @used = Hash.new(0) # what each job's as-used work costs
    client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ],
                            properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
    items = Array.new(@rng.rand(1..3)) { |i| CatalogItem.create!(name: "Service #{i}", unit: "each", unit_price: price, taxable: chance(0.7)) }
    @as_used = CatalogItem.create!(name: "Chemicals", unit: "each", unit_price: price(5.0..40.0), billed_as_used: true, taxable: chance(0.5)) if chance(0.6)
    asked = items + [ @as_used ].compact
    request = ServiceRequest.create!(client:, source: "phone", description: "The yard", services: asked.map { { "catalog_item_id" => _1.id, "name" => _1.name } })
    @quote = request.create_quote!(by: @owner)
    assert_equal asked.map(&:unit_price_cents), @quote.line_items.map(&:unit_price_cents), "the request's services at the catalog's prices"

    @quote.tax_rate_list = Array([ nil, "10", "6.25", %w[6 1.375] ].sample(random: @rng)).each_with_index.map { |percent, i| Pricing::TaxRate.new(name: "Tax #{i}", percent:) }
    @quote.line_items.each do |line|
      line.quantity = @rng.rand(1..6) unless line.billed_as_used
      line.set_discount("percent", @rng.rand(3..30).to_s) if !line.billed_as_used && chance(0.2)
    end
    case @rng.rand(4)
    when 0 then @quote.set_discount("percent", @rng.rand(3..20).to_s)
    when 1 then @quote.set_discount("amount", format("%.2f", @quote.totals.subtotal.cents * @rng.rand(0.02..0.15) / 100))
    end
    @quote.save!
    @quote.mark_sent!(by: @owner, channel: "link")
    @quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
    @log << "quote: #{describe(@quote.reload)}, tax #{@quote.tax_rate_list.map { _1.percent.to_s }}, discount #{@quote.discount_kind} #{@quote.discount_value}, total #{@quote.totals.total}"
  end

  def take_deposit
    kind, value = chance(0.5) ? [ "percent", @rng.rand(5..60).to_s ] : [ "amount", price ]
    deposit = QuoteDeposits.take!(@quote.reload, kind:, value:, by: @owner)
    note "#{kind} #{value}: #{deposit.number}"
    send_invoice(deposit)
  end

  def pay_something
    invoice = owing.sample(random: @rng) or return :nothing
    part = chance(0.6) ? invoice.balance : Money.new([ (invoice.balance.cents * @rng.rand(0.1..0.9)).round, 1 ].max, invoice.currency)
    note "#{part} of #{invoice.number}"
    pay(invoice, part)
  end

  # PAY-09: some of a payment goes back, recorded by staff (cash) or reported by the provider (card).
  def refund_something
    payment = payments.select { _1.refundable_cents.positive? && !_1.invoice.void? && !_1.invoice.draft? }.sample(random: @rng) or return :nothing
    invoice, cents = payment.invoice, chance(0.4) ? payment.refundable_cents : [ (payment.refundable_cents * @rng.rand(0.1..0.9)).round, 1 ].max
    note "#{cents} of #{invoice.number}, #{payment.payment_method}"
    if payment.online?
      report_refunds!(invoice, payment, payment.refunded_cents + cents)
      review_refunds(invoice) if chance(0.7)
    else
      kind = %w[owed_back still_owed].sample(random: @rng)
      note kind
      refund = invoice.record_refund!(payment, by: @owner, kind:, amount: Money.new(cents, "USD"), refunded_on: @business.today, reason: "Agreed", due_on: @business.today + 9)
      assert_empty refund.errors.full_messages
    end
  end

  def change_refund
    decision = RefundDecision.live.where(refund: Refund.live).order(:id).to_a.reject { _1.refund.invoice.void? || _1.refund.invoice.draft? }.sample(random: @rng) or return :nothing
    kind = (RefundDecision::KINDS.keys - [ decision.kind ]).sample(random: @rng)
    note "#{decision.amount_cents} of #{decision.refund.invoice.number}: #{decision.kind} to #{kind}"
    decision.refund.invoice.change_refund_decision!(decision, kind:, reason: "Wrong", by: @owner, due_on: @business.today + 9)
  end

  def refund_fails
    refund = Refund.live.order(:id).to_a.reject { _1.invoice.void? || _1.invoice.draft? }.sample(random: @rng) or return :nothing
    note "#{refund.amount_cents} of #{refund.invoice.number}"
    if refund.online? then fail_refund!(refund)
    else refund.invoice.cancel_refund!(refund, reason: "Never cashed", by: @owner)
    end
  end

  # Each refund waiting, decided whole or in two parts.
  def review_refunds(invoice)
    invoice.reload.refunds_under_review.each do |refund|
      while (room = invoice.reload.review_room_cents(refund.reload)).positive?
        kind = RefundDecision::KINDS.keys.sample(random: @rng)
        cents = chance(0.7) ? room : @rng.rand(1..room)
        note "#{cents}: #{kind}"
        invoice.decide_refund!(refund, kind:, by: @owner, amount_cents: cents, due_on: @business.today + 9)
      end
    end
  end

  def book_job
    left = to_do
    return :nothing if left.empty?

    picks = left.select { chance(0.6) }.presence || [ left.first ]
    picks = picks.to_h { |line| [ line.id, (chance(0.6) ? line.to_do_quantity : @rng.rand(1..line.to_do_quantity.ceil)).to_d.then { [ _1, line.to_do_quantity ].min }.to_s ] }
    job = Job.from_quote!(@quote.reload, by: @owner, picks:)
    note "#{job.number}: #{describe(job)}"
  end

  def bill_progress
    source = ([ @quote ] + open_jobs).sample(random: @rng)
    percent = [ nil, "50", @rng.rand(5..95).to_s ].sample(random: @rng)
    invoice = WorkBilling.bill_progress!(source.reload, by: @owner, percent:)
    note "#{percent || 100}% of #{source.number}: #{invoice.number} #{invoice.total}"
    return invoice.destroy! if invoice.total.zero? # part of the last cent: a draft that can't be sent
    send_invoice(invoice)
    @billing_begun = true
  end

  def raise_quote = change { |rows| rows.sample(random: @rng).then { |row| chance(0.5) ? row["quantity"] = (row["quantity"].to_d + @rng.rand(1..3)).to_s : row["unit_price"] = (row["unit_price"].to_d * @rng.rand(105..150) / 100).round(2).to_s } }
  def lower_quote = change { |rows| rows.sample(random: @rng).then { |row| chance(0.5) && row["quantity"].to_d > 1 ? row["quantity"] = (row["quantity"].to_d - 1).to_s : row["unit_price"] = (row["unit_price"].to_d * @rng.rand(50..95) / 100).round(2).to_s } }
  def add_to_quote = change { |rows| rows << { "key" => SecureRandom.uuid, "name" => "Extra #{rows.size}", "quantity" => @rng.rand(1..3).to_s, "unit_price" => price, "taxable" => chance(0.7) ? "1" : "0" } }

  # A change order: the client approves anything raised or added; only lower applies at once.
  def change
    as_used_keys = @quote.reload.line_items.select(&:billed_as_used).map(&:key)
    order = QuoteChangeOrder.start!(@quote, by: @owner, kind: "change")
    fixed, open = order.current_line_items.partition { |item| as_used_keys.include?(item.key) }.map do |lines|
      lines.map do |item|
        { "key" => item.key, "name" => item.name, "quantity" => item.quantity_for_form, "unit_price" => item.unit_price.to_s, "taxable" => item.taxable ? "1" : "0",
          "discount_kind" => item.discount_kind.to_s, "discount_value" => item.discount_value.to_s }
      end
    end
    yield open
    order.assign_rows(open + fixed)
    order.save!
    order.reload
    note order.summary.to_sentence
    before = @quote.reload.progress.totals.approved
    expected = order.total_change_cents
    if order.needs_approval?
      order.mark_sent!(by: @owner, channel: "link")
      order.reload.record_response!(:approve, link: @quote.reload.client_link!, version: order.reload.lock_version, signer_name: "Pat Lee", terms_accepted: "1", ip_address: "203.0.113.9")
    else
      order.apply_reduction!(by: @owner)
    end
    assert_equal expected, @quote.reload.progress.totals.approved - before, "what the client saw is what applied"
    @changed_since ||= @billing_begun
  end

  # A "Billed as used" service, added to a job on the way: no change order, and billed at its price.
  def use_as_used
    return :nothing unless @as_used && (job = open_jobs.sample(random: @rng))

    quantity = @rng.rand(1..4)
    job.reload.add_site_line!(user: @owner, by: @owner, quantity:, catalog_item: @as_used)
    cost = @as_used.unit_price_cents * quantity
    @used[job.id] += cost + (@as_used.taxable ? @quote.tax_rate_list.sum { (cost * _1.percent.to_d / 100).round } : 0)
    note "#{quantity} on #{job.number}"
  end

  def finish_job
    job = open_jobs.sample(random: @rng) or return :nothing
    complete_and_bill(job)
  end

  def drop_work
    line = to_do.sample(random: @rng) or return :nothing
    note line.name
    all = chance(0.5)
    warned = settled(BillingLedger.if_dropped(@quote.reload, line:)) if all
    @quote.reload.drop_work!(line.key, quantity: all ? nil : "1", note: nil, by: @owner)
    assert_equal warned, settled, "what the dialog warned of is what's so" if all
    @changed_since ||= @billing_begun
  end

  # A job cancelled, its work back to do or not going ahead.
  def cancel_job
    job = open_jobs.sample(random: @rng) or return :nothing
    work = chance(0.5) ? "rebook" : "not_going_ahead"
    note "#{job.number}, #{work}"
    warned = settled(BillingLedger.if_dropped(@quote.reload, job:)) if work == "not_going_ahead"
    job.reload.cancel!(by: @owner, work:, notify_client: false)
    @used.delete(job.id)
    assert_equal warned, settled, "what the dialog warned of is what's so" if warned
    @changed_since ||= @billing_begun
  end

  # Everything left is booked, done, billed and paid. Nothing here may be refused.
  def finish
    @log << "finish"
    open_jobs.each { complete_and_bill(_1) }
    if to_do.any?
      if chance(0.3) && @quote.reload.jobs.none?
        send_invoice(Invoice.from_quote!(@quote, by: @owner)) # billed straight from the quote
      else
        complete_and_bill(Job.from_quote!(@quote.reload, by: @owner, picks: to_do.to_h { [ _1.id, _1.to_do_quantity.to_s ] }))
      end
    end
    balanced!
    figures = @quote.reload.progress.totals
    assert_equal 0, figures.still_expected, "all done and billed: nothing still expected"

    # Deposits the client never paid have nothing left to come off: staff are warned, and void them
    # or stop asking for the rest (QuoteDeposits#unpaid_when_last).
    QuoteDeposits.new(@quote.reload).deposits.map(&:invoice).each do |deposit|
      next unless deposit.reload.sent_at && deposit.balance.positive?

      note "stop asking for #{deposit.number}"
      deposit.voidable? ? deposit.void!(reason: "The work is billed", by: @owner) : deposit.release!(by: @owner)
    end
    # PAY-09: every refund is reviewed, and a deposit's money refunded after it came off is billed back.
    Invoice.where(client_id: @quote.client_id).refunds_to_review.order(:id).each { review_refunds(_1) }
    QuoteDeposits.take_back!(@quote.reload, by: @owner).each { send_invoice(_1) } if QuoteDeposits.new(@quote.reload).take_back?
    figures = @quote.reload.progress.totals

    20.times { (invoice = owing.first) ? pay(invoice, invoice.balance) : break }
    assert_empty owing.map(&:number), "paying what's owed ends"
    paid = Payment.where(invoice_id: Invoice.where(client_id: @quote.client_id).select(:id)).counted_sum.to_i
    # Progress isn't capped by deposits (PAY-07), so a paid deposit can end with nothing to come off:
    # what's left of it is the client's, and is refunded.
    # PAY-09: refunds that were owed back are credits; and a client who paid again before a refund
    # failed has paid too much, for the business to give back.
    work = Invoice.where(client_id: @quote.client_id, kind: %w[work progress take_back]).where.not(status: "void").to_a
    over = work.sum { [ _1.amount_paid_cents + _1.refund_credit_cents - _1.total_cents, 0 ].max }
    figures = @quote.reload.progress.totals
    assert_equal figures.work_total, paid - figures.deposits.left - over + work.sum(&:refund_credit_cents), "paid in all, less what's left of deposits, plus credits = the work's total"
    assert_empty JobClaim.unreconciled_lines.pluck(:id), "claimed = the sum of live claims (JOB-09)"
    balanced!
    charged_for_the_work!
  end

  # --- What must hold after every step ----------------------------------------------------------------

  def balanced!
    sums = @quote.reload.progress.totals
    sent = Invoice.where(client_id: @quote.client_id).where.not(sent_at: nil).where.not(status: "void").to_a
    assert_equal sums.billed + sums.deposits.asked - sums.deposits.applied, sent.sum(&:total_cents), "invoices due = billed + deposits asked - deposits applied"
    charged_for_the_work!
    advice_works!
    assert_operator sums.still_expected, :>=, 0, "never less than nothing expected"
    QuoteDeposits.new(@quote).deposits.each do |deposit|
      assert_operator deposit.applied, :<=, deposit.paid, "#{deposit.invoice.number} comes off only once it's paid" unless deposit.invoice.refunds? # refunded since, it's billed back
    end
    sent.each do |invoice|
      assert_operator invoice.total_cents, :>=, 0, "#{invoice.number} charges no less than nothing"
      assert_operator invoice.tax_cents, :>=, 0, "#{invoice.number}'s tax"
      refunds_add_up!(invoice)
    end
  end

  # PAY-09: what's due, worked out here from the payments, refunds and decisions themselves.
  def refunds_add_up!(invoice)
    paid = Payment.where(invoice_id: invoice.id).to_a
    refunds = Refund.where(invoice_id: invoice.id, failed_at: nil).to_a
    credit = RefundDecision.where(refund_id: refunds.map(&:id), reversed_at: nil, kind: "owed_back").sum(:amount_cents).to_i
    kept = paid.sum(&:amount_cents) - refunds.sum(&:amount_cents)
    assert_equal [ kept, refunds.sum(&:amount_cents), credit ], [ invoice.amount_paid_cents, invoice.amount_refunded_cents, invoice.refund_credit_cents ], "#{invoice.number}: collected, less refunds; credits"
    due = [ invoice.total_cents - kept - credit - invoice.refund_review_cents - invoice.deposit_refunded_applied_cents - invoice.deposit_released_cents, 0 ].max
    assert_equal due, invoice.balance.cents, "#{invoice.number}: due = total - credits - (collected - refunded)"
    assert_equal due, Invoice.where(id: invoice.id).pick(Arel.sql(Invoice::OWED_SQL)).to_i, "#{invoice.number}: lists say the same"
    assert_equal due.zero?, invoice.paid?, "#{invoice.number} is #{invoice.status} with #{due} due" unless invoice.revising?
    decided = RefundDecision.where(refund_id: refunds.map(&:id), reversed_at: nil).group(:refund_id).sum(:amount_cents)
    refunds.each { assert_operator decided.fetch(_1.id, 0), :<=, _1.amount_cents - _1.settled_cents, "never decided for more than was refunded" }
  end

  # What's billed and still to bill is what the client approved, less what was dropped, plus the as-used
  # work at its price. That last part is worked out here, not by the app: nothing else may be added.
  def charged_for_the_work!
    used = @used.values.sum
    # An earlier invoice can have taken more of the discount off untaxed lines (or taxed ones) than
    # their part once the rest is dropped: less comes off the others, so the tax differs by that much.
    allowed = CENTS + tax_moved
    changes = @quote.reload.progress.totals.changes
    # Unless the invoices gave more of the discount than the work done earned, then the last of the work
    # was dropped: nothing charges that back, and staff are told how much (owner, 2026-12-22).
    ledger = BillingLedger.new(quote: @quote)
    changes += ledger.discount_over_given_cents
    assert_in_delta used, changes, allowed, "charged beyond what was approved: only the as-used work"
  end

  # What's owed to the client says what to do about it (OwedToClient). Voiding puts it right: done here,
  # then undone.
  def advice_works!
    ledger = BillingLedger.new(quote: @quote.reload)
    owed = ledger.summary[:owed]
    return unless owed.positive?

    advice = OwedToClient.new(ledger)
    step = advice.step
    @advice[step] += 1
    work = @quote.invoices.where(kind: %w[work progress]).where.not(sent_at: nil).where.not(status: "void").order(sent_at: :desc, id: :desc).to_a
    due, paid = work.sum { _1.balance.cents }, work.sum(&:amount_paid_cents)
    return assert_equal(true, work.any?(&:refund_review?), "review: a refund is waiting") if step == :review
    if step == :refund
      assert_equal [ 0, true ], [ due, paid >= owed ], "refund only once nothing's due, and only what was paid on them"
      return refund_works!(owed)
    end
    return refund_then_bill_again_works!(advice, owed) if step == :refund_then_bill_again

    paid += work.sum(&:refund_credit_cents)
    return assert_operator([ due, paid ].min, :>, 0, "refund later: some paid or credited, some due") if step == :refund_later

    return assert_operator(owed, :<=, CENTS, "only cents are put down to rounding") if step == :rounding

    before, allowed = @quote.progress.totals.billed, CENTS + tax_moved # billed again, the discount falls by group as it should have
    # Billing it all again also puts right any discount given past the work done, which staff are told of.
    regained = step == :bill_all_again ? ledger.discount_over_given_cents : 0
    ActiveRecord::Base.transaction(requires_new: true) do
      note "#{step} #{advice.invoice&.number} for #{owed}"
      (advice.invoice ? [ advice.invoice ] : work).each { _1.reload.void!(reason: "Too high", by: @owner) }
      unless step == :void
        @quote.reload.jobs.order(:id).select { |job| job.status == "completed" && job.line_items.any? { |line| InvoiceLineItem.where(job_line_item_id: line.id, final: true).where.not(invoice_status: "void").none? } }
              .each { send_invoice(Invoice.from_job!(_1.reload, by: @owner)) }
        send_invoice(Invoice.from_quote!(@quote.reload, by: @owner)) if to_do.any?
      end
      after = @quote.reload.progress.totals
      # Voiding progress for dropped work takes off what it charged; what's left has its own step.
      expected = step == :void ? owed - advice.invoice.total_cents : 0
      assert_in_delta expected, after.owed, CENTS, "#{step} leaves nothing owed"
      assert_in_delta before - owed + expected + regained, after.billed, allowed, "#{step} takes off what was owed"
      raise ActiveRecord::Rollback
    end
    @quote.reload
  end

  # A deposit paid for the work: refund what they paid towards what's owed, then the invoice it covered
  # is the one to void and bill again, and that settles it.
  def refund_then_bill_again_works!(advice, owed)
    covered, rest = advice.covered, advice.refund_cents
    ActiveRecord::Base.transaction(requires_new: true) do
      note "refund #{rest} of #{owed}, then bill #{covered.number} again"
      paid = payments.select { _1.invoice.kind.in?(%w[work progress]) && !_1.invoice.void? }
      paid.sort_by { _1.invoice_id == covered.id ? 0 : 1 }.each do |payment|
        cents = [ payment.reload.refundable_cents, rest ].min
        next unless cents.positive?

        refund_as_owed_back!(payment, cents)
        rest -= cents
      end
      assert_equal 0, rest, "they'd paid that much"
      again = OwedToClient.new(BillingLedger.new(quote: @quote.reload))
      assert_equal [ :bill_again, covered.id ], [ again.step, again.invoice&.id ], "then it's the one to bill again"
      covered.reload.void!(reason: "Too high", by: @owner)
      @quote.reload.jobs.order(:id).select { |job| job.status == "completed" && job.line_items.any? { |line| InvoiceLineItem.where(job_line_item_id: line.id, final: true).where.not(invoice_status: "void").none? } }
            .each { send_invoice(Invoice.from_job!(_1.reload, by: @owner)) }
      assert_in_delta 0, @quote.reload.progress.totals.owed, CENTS, "refund_then_bill_again leaves nothing owed"
      raise ActiveRecord::Rollback
    end
    @quote.reload
  end

  def refund_as_owed_back!(payment, cents)
    invoice = payment.invoice
    return invoice.record_refund!(payment, by: @owner, kind: "owed_back", amount: Money.new(cents, "USD"), refunded_on: @business.today, reason: "Owed") unless payment.online?

    report_refunds!(invoice, payment, payment.refunded_cents + cents)
    refund = invoice.reload.refunds.last
    invoice.decide_refund!(refund, kind: "owed_back", by: @owner) if invoice.review_room_cents(refund).positive?
  end

  # PAY-09: refunded, and confirmed as owed back, nothing is owed and nothing is due.
  def refund_works!(owed)
    ActiveRecord::Base.transaction(requires_new: true) do
      note "refund #{owed}"
      payments.select { _1.invoice.kind.in?(%w[work progress]) && !_1.invoice.void? }.each do |payment|
        cents = [ payment.reload.refundable_cents, owed ].min
        next unless cents.positive?

        invoice = payment.invoice
        if payment.online?
          report_refunds!(invoice, payment, payment.refunded_cents + cents)
          room = invoice.reload.review_room_cents(refund = invoice.refunds.last)
          invoice.decide_refund!(refund, kind: "owed_back", by: @owner) if room.positive?
          owed -= room
        else
          refund = invoice.record_refund!(payment, by: @owner, kind: "owed_back", amount: Money.new(cents, "USD"), refunded_on: @business.today, reason: "Owed")
          owed -= cents - refund.settled_cents
        end
      end
      assert_equal [ 0, 0 ], [ BillingLedger.new(quote: @quote.reload).summary[:owed], owing.select { _1.kind.in?(%w[work progress]) }.sum { _1.balance.cents } ], "refunded: nothing owed, nothing due" if owed.zero?
      raise ActiveRecord::Rollback
    end
    @quote.reload
  end

  # The tax on what invoices took of the discount off one tax group past its part, so off the others less.
  def tax_moved
    moved = BillingLedger.new(quote: @quote.reload).net_outstanding_by_group.values.sum { [ -_1, 0 ].max }
    (moved * @quote.tax_rate_list.sum { _1.percent.to_d } / 100).ceil
  end

  # What's settled of the discount with nothing left to bill: owed to the client, or given past its part.
  def settled(ledger = BillingLedger.new(quote: @quote.reload)) = [ ledger.discount_left_over_cents, ledger.discount_over_given_cents ]

  # --- Helpers ----------------------------------------------------------------------------------------

  def complete_and_bill(job)
    note "complete #{job.number}"
    job.reload.complete!(by: @owner)
    invoice = Invoice.from_job!(job.reload, by: @owner)
    note "#{invoice.number} #{invoice.total}"
    send_invoice(invoice)
    @billing_begun = true
  end

  def send_invoice(invoice) = invoice.reload.mark_sent!(by: @owner, channel: "link")
  def payments = Payment.where(invoice_id: Invoice.where(client_id: @quote.client_id).select(:id)).includes(:invoice).order(:id).to_a

  # In cash, or by card online.
  def pay(invoice, amount)
    invoice.reload
    return invoice.record_payment!(by: @owner, amount: amount.to_s, received_on: @business.today, payment_method: "cash") if chance(0.5)

    cents = amount.is_a?(Money) ? amount.cents : (amount.to_d * 100).round
    invoice.record_online_payment!(intent_id: "pi_#{SecureRandom.hex(6)}", amount_cents: cents, currency: invoice.currency)
  end
  def owing = Invoice.where(client_id: @quote.client_id, status: Invoice::OUTSTANDING).order(:id).select { _1.balance.positive? }
  def open_jobs = @quote.reload.jobs.order(:id).select(&:open?)
  def to_do = @quote.reload.line_items.reject(&:billed_as_used).select { _1.to_do_quantity.positive? }
  def price(range = 15.0..600.0) = format("%.2f", @rng.rand(range))
  def chance(odds) = @rng.rand < odds
  def note(text) = @log << "  #{text}"
  def describe(record) = record.line_items.map { "#{_1.quantity.to_d.to_s("F")} x #{_1.name} at #{_1.unit_price}#{" (untaxed)" unless _1.taxable}#{" less #{_1.discount_value}%" if _1.discount_kind}" }.join("; ")
end
