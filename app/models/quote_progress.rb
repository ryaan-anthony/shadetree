# QTE-09: where an approved quote's work stands, for the client's quote page and the staff quote
# page. Read once per page, from the quote's lines, their claims (JOB-09), the jobs' visits and
# what's been billed (PAY-06, PAY-08's BillingLedger).
#
# Each line is split by quantity into parts: to do, booked for a date (an open job's next visit;
# a job with nothing booked is to do), done on a date (a completed job, or billed directly), billed
# (a final bill on an invoice that went out, never a draft) or not going ahead (with its note). A
# completed job that did less than it booked shows "Done: 5 of 6" (a shortfall).
#
# The money, each with tax, from invoices that went out only. One definition, shared with a progress
# invoice's "Left to bill" (BillingCredits#progress_summary):
#
#   billed           what the quote's sent invoices (work and progress, as the client has them)
#                    charged, after every discount
#   still_expected   PAY-08's own figure for what's still to come: the quote's unsent work drafts as
#                    they stand, plus the rest of the work (live jobs' lines not billed, work still
#                    to do, not work marked not going ahead) priced as one more work invoice would
#                    bill it: the discount left all applied, progress and over-billing credited where
#                    PAY-08 can credit them (`forward_cents`). So once everything's billed it's $0,
#                    and over-billing that no work can take isn't netted against what's still due.
#   work_total       billed + still expected: "Total for the work"
#   approved         the approved quote's total
#   not_going_ahead  what work marked not going ahead would have come to (QuoteValue with it, less
#                    without it), and shortfall the same for what completed jobs did short
#   extra_discount   what staff took off work invoices themselves, with the tax it saved (owner,
#                    2026-12-02): the invoice's own discount, a line's discount or price below its job
#                    or quote line's, and a typed negative line
#   added            the balancing row: work added on site, prices and tax changed, lines typed or
#                    priced higher on invoices, and the cents tax and discount placement move, so
#                    approved + added - not going ahead - shortfall - billed - extra = still expected
#
# PAY-07: every figure above is before deposits. A deposit isn't billed work, and a work invoice's
# deposit applied only moves money paid up front, so Billed is what the work invoices charged
# (`charged`, before their deposit and take-back credits) and still expected is the work to come.
# The deposits are their own figures (`deposits`: QuoteDeposits' paid, applied, left), and a deposit
# is capped at `still_expected_cents` less deposits not yet applied.
# Later specs hook in here: JOB-10 gives recurring quotes a series view
# (approved = per occurrence × occurrences; still expected = occurrences left) instead of this one;
# QTE-10: `approved` is the quote on PAY-08's base (KeptPrices, ADR 0031's amendment): completed and
# billed work at the price it kept through a change order, the rest at the line's current price.
# Not BillingLedger#kept_value_cents, which counts invoice amounts (staff's own invoice discounts
# would then come off twice, against "Extra discount on invoices").
class QuoteProgress
  # In the order a line lists them: furthest along first.
  STATES = %i[billed done booked to_do not_going_ahead].freeze

  # quantity: how much of the line; on: the date booked or done; invoice: what billed it;
  # of: for a shortfall, what the job booked ("Done: 5 of 6"); note: not going ahead's; draft: to
  # do, on a direct bill not sent yet (staff see "In a draft invoice").
  Part = Data.define(:state, :quantity, :on, :invoice, :of, :note, :draft) do
    def initialize(state:, quantity:, on: nil, invoice: nil, of: nil, note: nil, draft: nil) = super
    def key = [ state, on, invoice&.id, of, note, draft&.id ]
  end

  # One quote line: its parts, its value (the amount the quote shows for it) and progress billed on
  # it not yet credited ("Billed $X of $Y").
  Row = Data.define(:line, :parts, :value_cents, :progress_cents, :finished) do
    def split? = parts.size > 1
    alias_method :finished?, :finished
  end

  # A line added during the work: on site (JOB-09, on a job from this quote; job set) or typed on
  # one of the quote's invoices (job nil). billed_cents: what was billed for it, with tax.
  Added = Data.define(:line, :job, :billed_cents, :invoice)

  # Cents, each with tax. deposits: QuoteDeposits::Summary (PAY-07), apart from the rest.
  Totals = Data.define(:approved, :added, :not_going_ahead, :shortfall, :billed, :extra_discount, :work_total, :over_billed, :owed, :refunded, :deposits, :still_expected) do
    # What the pages show as "Added during the work" (or "Changes"): the balancing row without
    # over-billing and what's owed back, which get rows of their own (both are in Billed so far for
    # money that pays for no work). approved + changes - not going ahead - shortfall - billed
    # + over_billed + owed + refunded - extra = still expected. refunded (PAY-09): what they got back
    # because it was owed; Billed so far keeps what the invoices charged.
    def changes = added - over_billed - owed - refunded
  end

  attr_reader :quote

  # ledger: the page's BillingLedger for this quote, when it has one already.
  def initialize(quote, ledger: nil)
    @quote = quote
    @business = quote.business
    @ledger = ledger
    @all_lines = quote.line_items.to_a
    # A line with nothing to do (quantity 0) isn't work: it isn't listed, counted or waited for.
    @lines = @all_lines.select { _1.quantity.to_d.positive? }
    @jobs = quote.jobs.to_a.index_by(&:id)
    @claims = JobClaim.where(quote_line_item_id: @lines.map(&:id)).includes(:job_line_item, invoice_line_item: :invoice).order(:id).to_a
    @job_lines = JobLineItem.where(job_id: @jobs.keys).includes(:claim, :catalog_item).order(:position, :id).to_a
    @job_lines.each { _1.association(:job).target = @jobs[_1.job_id] } # their currency, without a query each
  end

  # --- Lines ------------------------------------------------------------------------------

  def rows
    @rows ||= @all_lines.zip(quote_totals.lines).select { _1.first.quantity.to_d.positive? }.map do |line, result|
      # "Billed $X of $Y": both with tax, after discounts (the line's own and its part of the quote's).
      Row.new(line:, parts: parts_of(line), value_cents: with_tax([ [ result.subtotal.cents - quote_part(line), line.taxable ] ]), progress_cents: progress_held(line),
              finished: finished?(line))
    end
  end

  # Finished: nothing to do, and every live claim on it is done: a completed job, or a direct bill
  # that went out (a draft's work is still to do for the client).
  def finished?(line)
    line.to_do_quantity <= 0 && live_claims(line).all? { _1.job_id ? job(_1).status == "completed" : sent_final?(_1.invoice_line_item) }
  end

  def finished_count = @lines.count { finished?(_1) }
  def line_count = @lines.size

  # Closed once every line is done or not going ahead (a quote with no lines never closes).
  def all_finished? = @lines.any? && @lines.all? { finished?(_1) }

  # Staff: "2 of 3 done" (done or not going ahead).
  def done_label = "#{finished_count} of #{line_count} done"

  # Every line marked not going ahead in full: nothing was done (the closed banner says so).
  def all_dropped? = @lines.any? && @lines.all? { _1.not_going_ahead_quantity.to_d >= _1.quantity.to_d }

  # The client: "1 done · 1 not going ahead · 1 to go". A finished line none of which was done is
  # not going ahead; any other finished line is done.
  def client_label
    finished, to_go = @lines.partition { finished?(_1) }
    dropped, done = finished.partition { _1.not_going_ahead_quantity.to_d >= _1.quantity.to_d }
    [ ("#{done.size} done" if done.any?), ("#{dropped.size} not going ahead" if dropped.any?), ("#{to_go.size} to go" if to_go.any?) ].compact.join(" · ")
  end

  # Lines added on site to the quote's live jobs, with what's been billed for each. One a change order
  # offered is the client's to decide: it's in that change order, never here, until approved (#642).
  def added
    @added ||= begin
      on_site = @job_lines.select { _1.claim.nil? && job_by_id(_1.job_id)&.status != "cancelled" && !ledger.held?(_1) }.map do |job_line|
        bill = sent_finals.find { _1.job_line_item_id == job_line.id }
        Added.new(line: job_line, job: job_by_id(job_line.job_id), billed_cents: (pricing(bill.invoice)[:lines][bill.key] if bill), invoice: bill&.invoice)
      end
      typed = work_invoices.flat_map do |invoice|
        pricing(invoice)[:typed].map { |line| Added.new(line:, job: nil, billed_cents: pricing(invoice)[:lines][line.key], invoice:) }
      end
      on_site + typed
    end
  end

  # --- Money --------------------------------------------------------------------------------

  def totals
    @totals ||= begin
      approved = quote_totals.total.cents # QTE-10: on PAY-08's base (KeptPrices)
      value = QuoteValue.new(quote).total_cents
      dropped = [ QuoteValue.new(quote, dropped: true).total_cents - value, 0 ].max
      short = [ QuoteValue.new(quote, booked: true).total_cents - value, 0 ].max
      billed = sent_invoices.sum { _1.charged_document.totals.charged.cents }
      extra = work_invoices.sum { pricing(_1)[:extra] }
      still = forward_cents
      work_total = billed + still
      summary = ledger.summary
      Totals.new(approved:, added: work_total + extra + dropped + short - approved, not_going_ahead: dropped, shortfall: short, billed:, extra_discount: extra,
                 work_total:, over_billed: over_billed_cents, owed: summary[:owed], refunded: summary[:refunded], deposits: deposits.summary, still_expected: still)
    end
  end

  # PAY-08's figure for what's still to come, with tax: the quote's work drafts not sent yet as they
  # stand, and the rest of its work as one more work invoice would bill it (`forward_invoice`).
  def forward_cents
    @forward_cents ||= unsent_work_drafts.sum { _1.totals.charged.cents } + credited_twice_cents + [ forward_invoice&.totals&.charged&.cents.to_i, 0 ].max
  end

  # The rest of the quote's work as one work invoice, in memory, never saved: each live job's lines
  # not on an invoice yet (at their prices, at the job's tax rates), and what's still to do of the
  # quote's lines, billed directly. PAY-08 works out its shares, the discount left ("Apply all"),
  # its tax on what went out before, and the credits for progress and over-billing, as it would for
  # a real one. Nil when nothing is left.
  def forward_invoice
    return @forward_invoice if defined?(@forward_invoice)

    live = @jobs.values.reject { _1.status == "cancelled" }.index_by(&:id)
    job_lines = @job_lines.select { live.key?(_1.job_id) && !ledger.held?(_1) } # #642: offered, not approved
    on_invoices = WorkBilling.billed_job_line_ids(job_lines.map(&:id))
    job_lines = job_lines.reject { on_invoices.include?(_1.id) }
    to_do = @lines.select { _1.to_do_quantity.positive? }
    return @forward_invoice = nil if job_lines.empty? && to_do.empty?

    invoice = Invoice.new(business: quote.business, client: quote.client, quote:, currency: quote.currency, kind: "work", tax_rates: quote.tax_rates,
                          prices_include_tax: quote.prices_include_tax)
    # Built straight from the source lines (catalog item by id, nothing looked up), so the forecast
    # costs the same few queries however many lines there are.
    (job_lines + to_do).each_with_index do |line, position|
      job_line = line if line.is_a?(JobLineItem)
      item = invoice.line_items.build(key: SecureRandom.uuid, position:, name: line.name, description: line.description, unit: line.unit, taxable: line.taxable,
                                      unit_price_cents: line.unit_price_cents, catalog_item_id: line.catalog_item_id, final: true,
                                      quantity: job_line ? line.quantity : line.to_do_quantity,
                                      job_line_item_id: job_line&.id, quote_line_item_id: job_line ? line.claim&.quote_line_item_id : line.id,
                                      tax_rates: (live[line.job_id].tax_rates if job_line))
      # A percent discount is copied; a fixed one comes as a share.
      item.assign_attributes(discount_kind: "percent", discount_percent: line.discount_percent) if line.discount_kind == "percent"
    end
    invoice.quote_discount_applied = "all"
    invoice.forecast = true
    invoice.define_singleton_method(:lock_billing!) { nil } # a read: the page holds no locks
    invoice.send(:assign_tax_prior)
    invoice.send(:work_out_credits)
    @forward_invoice = invoice
  end

  # Over-billed: what was charged past the work's value that no invoice still to come can take off
  # (the drafts as they stand, and one more for the rest of the work): progress it can't credit, with
  # tax and less what was refunded as owed back, and the quote's discount it has no room for. So
  # billing past what's left of a line shows as that at once, not as work added (#756, #772). Once
  # nothing is left to bill it's owed to the client instead (BillingLedger#summary).
  def over_billed_cents
    return ledger.summary[:over_billed] if ledger.nothing_left_to_bill?

    coming = unsent_work_drafts + [ forward_invoice ].compact
    credited = coming.flat_map { credits_with_tax(_1) }.sum(&:last) - credited_twice_cents
    no_room = ledger.discount_left_over_cents.positive? ? 0 : BillingLedger.discount_owed_cents(coming.flat_map(&:quote_discount_parts)) # else it's owed already (#759)
    [ ledger.uncredited_with_tax.values.sum - credited, 0 ].max + no_room
  end

  # Each draft credits as if it goes out next, so two can credit the same progress: the second is worked
  # out again once the first is sent, and charges this much more.
  def credited_twice_cents
    @credited_twice_cents ||= begin
      left = ledger.uncredited_with_tax
      unsent_work_drafts.flat_map { credits_with_tax(_1) }.group_by(&:first).sum { |id, credits| [ credits.sum(&:last) - left.fetch(id, 0), 0 ].max }
    end
  end

  # [progress line id, cents with tax] for each credit an invoice takes before tax.
  def credits_with_tax(invoice) = invoice.credits.select(&:pre_tax?).map { [ _1.source_line_item_id, _1.amount_cents + _1.tax_charged.sum { |tax| tax["cents"].to_i } ] }

  # The quote's work invoices not sent yet (drafts, not void): what they'll charge when they go out.
  def unsent_work_drafts
    @unsent_work_drafts ||= Invoice.where(quote_id: quote.id).or(Invoice.where(id: InvoiceJob.where(job_id: @jobs.keys).select(:invoice_id)))
           .where(kind: "work", status: "draft", sent_at: nil).includes(:line_items, :revisions, credits: :source_invoice).to_a
  end

  # What the client is still expected to pay for this quote's work, with tax: the figure PAY-07
  # caps deposits with (less deposits not yet applied) and QTE-10 and JOB-10 build on.
  def still_expected_cents = totals.still_expected

  def ledger = @ledger ||= BillingLedger.new(quote:)

  # PAY-07: the quote's deposits, read once for the page (they share this progress).
  def deposits = @deposits ||= QuoteDeposits.new(quote, progress: self)

  # { invoice id => its newest active client link } for the invoices that billed this quote's work,
  # in one query, and only the quote's own client's (a link never points at someone else's bill).
  def invoice_links
    @invoice_links ||= ClientLink.active.where(linkable_type: "Invoice", linkable_id: sent_finals.map(&:invoice).select { _1.client_id == quote.client_id }.map(&:id))
                                 .order(:created_at).index_by(&:linkable_id)
  end

  # Public for a progress invoice's summary (BillingCredits#progress_summary).
  # The quote's work and progress invoices that went out and aren't void: its own, and its jobs'.
  def sent_invoices
    @sent_invoices ||= Invoice.where(quote_id: quote.id).or(Invoice.where(id: InvoiceJob.where(job_id: @jobs.keys).select(:invoice_id)))
                              .where(kind: %w[work progress]).where.not(status: "void").where.not(sent_at: nil)
                              .includes(:line_items, :revisions, credits: :source_invoice).order(:id).to_a
  end

  private

  # QTE-10: the approved quote on PAY-08's base: completed or billed work at the price it was kept
  # at, the rest at the current price (KeptPrices); the quote's own totals until a price changes.
  def quote_totals
    @quote_totals ||= begin
      @claims.each { _1.association(:job).target = @jobs[_1.job_id] if _1.job_id && @jobs[_1.job_id] }
      KeptPrices.new(quote, claims: @claims.select(&:kept_unit_price_cents)).totals
    end
  end

  def job(claim) = @jobs[claim.job_id] || claim.job
  def job_by_id(id) = @jobs[id]

  def live_claims(line) = @claims.select { _1.quote_line_item_id == line.id && live?(_1) }

  def live?(claim)
    return job(claim).status != "cancelled" if claim.job_id

    claim.invoice_line_item && !claim.invoice_line_item.invoice.void?
  end

  def parts_of(line)
    parts = live_claims(line).map { part_for(_1) }
    parts << Part.new(state: :to_do, quantity: line.to_do_quantity) if line.to_do_quantity.positive?
    parts << Part.new(state: :not_going_ahead, quantity: line.not_going_ahead_quantity.to_d, note: line.not_going_ahead_note) if line.not_going_ahead?
    merge(parts.reject { _1.quantity.zero? && _1.state != :not_going_ahead }).sort_by { STATES.index(_1.state) }
  end

  def part_for(claim)
    return direct_part(claim) unless claim.job_id

    job = job(claim)
    if job.open?
      on = next_visits[job.id]
      return Part.new(state: on ? :booked : :to_do, quantity: claim.quantity.to_d, on:)
    end
    job_line = claim.job_line_item
    done = job_line ? job_line.quantity.to_d : claim.quantity.to_d
    of = claim.quantity.to_d if done < claim.quantity.to_d
    bill = job_line && sent_finals.find { _1.job_line_item_id == job_line.id }
    if bill
      Part.new(state: :billed, quantity: done, invoice: bill.invoice, of:)
    else
      Part.new(state: :done, quantity: done, on: job.completed_at&.in_time_zone(@business.time_zone)&.to_date, of:)
    end
  end

  # PAY-06's direct billing: done and billed with no job, once its invoice went out. Until then it's
  # to do for the client (staff see the draft).
  def direct_part(claim)
    invoice = claim.invoice_line_item.invoice
    return Part.new(state: :billed, quantity: claim.quantity.to_d, invoice:) if invoice.sent_at && sent_final?(claim.invoice_line_item)

    Part.new(state: :to_do, quantity: claim.quantity.to_d, draft: invoice)
  end

  # Parts that read the same are one part ("To do" from an unbooked job and the rest to do).
  def merge(parts)
    parts.group_by(&:key).map do |_, same|
      same.first.with(quantity: same.sum(&:quantity), of: (same.sum { _1.of || _1.quantity } if same.any?(&:of)))
    end
  end

  # Each open job's next visit date: the first one still to happen.
  def next_visits
    @next_visits ||= Visit.open.where(job_id: @jobs.values.select(&:open?).map(&:id)).group(:job_id).minimum(:scheduled_on)
  end

  # What completed jobs booked and didn't do, on this line.
  def shortfall_quantity(line)
    live_claims(line).select { _1.job_id && job(_1).status == "completed" }.sum do |claim|
      done = claim.job_line_item ? claim.job_line_item.quantity.to_d : claim.quantity.to_d
      [ claim.quantity.to_d - done, 0 ].max
    end
  end

  # Progress billed on a line (directly, or on its jobs' lines) that went out and isn't credited yet,
  # with its tax.
  def progress_held(line)
    ids = live_claims(line).filter_map(&:job_line_item_id)
    ledger.progress.select { _1.invoice.sent_at && (_1.quote_line_item_id == line.id || ids.include?(_1.job_line_item_id)) }
          .sum { [ ledger.charged_with_tax(_1) - ledger.credited_with_tax(_1) - ledger.refunded_of(_1).sum, 0 ].max }
  end

  # A quantity of a line at its current price, after its own discount and its part of the quote's
  # discount, both in proportion to the quantity: net, before tax.
  def value(line, quantity)
    quantity = quantity.to_d
    return 0 unless quantity.positive? && line.quantity.to_d.positive?

    gross = round(quantity * line.unit_price_cents.to_i)
    off = case line.discount_kind
    when "percent" then round(gross * line.discount_percent.to_d / 100)
    when "amount" then round(line.discount_amount_cents.to_i * quantity / line.quantity.to_d)
    else 0
    end
    [ gross - off - round(quote_part(line) * quantity / line.quantity.to_d), 0 ].max
  end

  # A line's part of the quote's discount, as the quote spreads it (PAY-08). Recurring quotes don't
  # share it (JOB-10).
  def quote_part(line)
    return 0 if quote.recurring?

    @parts ||= @lines.zip(quote_totals.lines).to_h { |item, result| [ item.id, (result.subtotal - result.taxable).cents ] }
    @parts.fetch(line.id, 0)
  end

  # [[net cents, taxable?]] with the quote's tax added once per rate (none when its prices include it).
  def with_tax(amounts)
    net = amounts.sum(&:first)
    return net if quote.prices_include_tax

    taxable = amounts.select(&:last).sum(&:first)
    net + quote.tax_rate_list.sum { round(taxable * _1.percent.to_d / 100) }
  end

  # Final bills of this quote's work on invoices that went out (not void, not drafts), as the client
  # has them: a line added on a revision not sent yet isn't billed.
  def sent_finals = @sent_finals ||= ledger.finals.select { sent_final?(_1) }

  def sent_final?(bill) = bill.invoice.sent_at.present? && !bill.invoice.void? && ledger.charged_keys(bill.invoice).include?(bill.key)

  def work_invoices = sent_invoices.select { _1.kind == "work" }

  # A work invoice as the client has it, priced without its credits (they only move money billed
  # earlier, so a credit bigger than the charge can't hide what a line added): as charged; at its
  # origin (lines tied to the quote's work at their job or quote line's price and discount); and
  # "up" (tied lines at the higher of their price and the origin's, typed positive lines, no own
  # discount). { extra: up - charged, added: up - origin, typed: lines typed on it, lines: { key =>
  # what each line added on site or typed charged, with tax } }.
  def pricing(invoice)
    (@pricing ||= {})[invoice.id] ||= begin
      document = invoice.charged_document
      links = invoice.charged_links
      rows = document.current_line_items.map { |line| [ line, *origin(links.fetch(line.key, {}), invoice, line) ] }
      priced = lambda do |list, own: nil|
        Pricing::DocumentTotals.new(currency: invoice.currency, discount: own, prices_include_tax: document.prices_include_tax, share: document.share_parts, prior: document.prior_tax,
                                    lines: list.map { |line, discount, price| priced_line(document, line, discount, price) }).total.cents
      end
      tied, typed = rows.partition { _2 }
      typed = typed.map(&:first).select { _1.unit_price_cents.to_i.positive? }
      origin = priced.(tied.map { |line, _, discount, price| [ line, discount, price ] })
      up = priced.(tied.map { |line, _, discount, price| [ line, discount, [ line.unit_price_cents.to_i, price ].max ] } + typed.map { [ _1, nil, nil ] })
      as_charged = rows.map { |line, *| [ line, line.pricing_discount, nil ] }
      charged = priced.(as_charged, own: document.pricing_discount)
      # What each line added on site or typed on it charged, with tax: the total with and without it.
      added_lines = rows.select { |line, tied_line, *| !tied_line || ledger.job_line(links.dig(line.key, "job_line_item_id"))&.claim.nil? }.map(&:first)
      { added: up - origin, extra: [ up - charged, 0 ].max, typed: rows.reject { _2 }.map(&:first),
        lines: added_lines.to_h { |line| [ line.key, charged - priced.(as_charged.reject { _1.first.equal?(line) }, own: document.pricing_discount) ] } }
    end
  end

  def priced_line(document, line, discount, price)
    pricing = line.to_pricing(document.tax_rate_list).with(discount:)
    price ? pricing.with(unit_price: Money.new(price, document.currency)) : pricing
  end

  # [tied to the quote's work?, the discount and price (cents) it carries from there] for an invoice
  # line's links: a job line's own (lines added on site too: they're in the job's Value); a quote
  # line billed directly, its price and percent (a fixed one comes as a share); a line typed on the
  # invoice, not tied.
  # QTE-10: a direct bill made before a change order changed its line's price keeps the price it had.
  def origin(links, invoice = nil, line = nil)
    job_line = ledger.job_line(links["job_line_item_id"]) if links["job_line_item_id"]
    if job_line then [ true, job_line.pricing_discount, job_line.unit_price_cents.to_i ]
    elsif (quote_line = ledger.quote_line(links["quote_line_item_id"]))
      claim = invoice && @claims.find { _1.kept_unit_price_cents && _1.invoice_line_item&.invoice_id == invoice.id && _1.invoice_line_item.key == line&.key }
      return [ true, (Pricing::Discount.percent(claim.kept_discount_percent) if claim.kept_discount_percent.to_d.positive?), claim.kept_unit_price_cents.to_i ] if claim

      [ true, (quote_line.pricing_discount if quote_line.discount_kind == "percent"), quote_line.unit_price_cents.to_i ]
    else [ false, nil, nil ]
    end
  end

  def round(value) = value.to_d.round(0, Money::ROUNDING).to_i
end
