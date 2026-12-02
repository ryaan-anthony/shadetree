# QTE-09: where an approved quote's work stands, for the client's quote page and the staff quote
# page. Read once per page, from the quote's lines, their claims (JOB-09), the jobs' visits and
# what's been billed (PAY-06, PAY-08's BillingLedger).
#
# Each line is split by quantity into parts: to do, booked for a date (an open job's next visit;
# a job with nothing booked is to do), done on a date (a completed job, or billed directly), billed
# (a final bill on an invoice that went out, never a draft) or not going ahead (with its note). A
# completed job that did less than it booked shows "Done: 5 of 6" (a shortfall).
#
# The money, each with tax, after discounts (a line's own, and its part of the quote's discount as
# the quote spreads it, PAY-08), from invoices that went out only:
#
#   approved         the quote valued on PAY-08's base (completed or billed quantity at the price
#                    kept, the rest at the current price; QTE-10 changes prices)
#   not_going_ahead  work marked not going ahead, at the current price
#   shortfall        what completed jobs did short of what they booked, at the current price
#   billed           final bills after shares (before any staff discount on the invoice), plus
#                    progress not yet credited; deposits aren't billing (PAY-07)
#   still_expected   max(0, approved - not going ahead - shortfall - billed)
#
# Tax is worked out here on each total, and on each invoice per invoice, so totals can differ by a
# few cents (the page says so).
#
# Later specs hook in here: PAY-07 adds deposits (paid, applied, left) and caps a deposit at
# `still_expected_cents` less deposits not yet applied; JOB-10 gives recurring quotes a series view
# (approved = per occurrence × occurrences; still expected = occurrences left) instead of this one;
# QTE-10's changed prices reach `approved` through BillingLedger#kept_value_cents and the line's
# current price.
class QuoteProgress
  # In the order a line lists them: furthest along first.
  STATES = %i[billed done booked to_do not_going_ahead].freeze

  # quantity: how much of the line; on: the date booked or done; invoice: what billed it;
  # of: for a shortfall, what the job booked ("Done: 5 of 6"); note: not going ahead's.
  Part = Data.define(:state, :quantity, :on, :invoice, :of, :note) do
    def key = [ state, on, invoice&.id, of, note ]
  end

  # One quote line: its parts, its value (the amount the quote shows for it) and progress billed on
  # it not yet credited ("Billed $X of $Y").
  Row = Data.define(:line, :parts, :value_cents, :progress_cents, :finished) do
    def split? = parts.size > 1
    alias_method :finished?, :finished
  end

  # A line added during the work (JOB-09, on a job from this quote): what was billed for it.
  Added = Data.define(:line, :job, :billed_cents, :invoice)

  # Cents, each with tax. deposits: nil until PAY-07.
  Totals = Data.define(:approved, :not_going_ahead, :shortfall, :billed, :over_billed, :owed, :deposits, :still_expected)

  attr_reader :quote

  def initialize(quote)
    @quote = quote
    @business = quote.business
    @lines = quote.line_items.to_a
    @jobs = quote.jobs.to_a.index_by(&:id)
    @claims = JobClaim.where(quote_line_item_id: @lines.map(&:id)).includes(:job_line_item, invoice_line_item: :invoice).order(:id).to_a
    @job_lines = JobLineItem.where(job_id: @jobs.keys).includes(:claim).order(:position, :id).to_a
  end

  # --- Lines ------------------------------------------------------------------------------

  def rows
    @rows ||= @lines.zip(quote_totals.lines).map do |line, result|
      Row.new(line:, parts: parts_of(line), value_cents: result.subtotal.cents, progress_cents: progress_held(line), finished: finished?(line))
    end
  end

  # Finished: nothing to do, and every live claim on it is done (a completed job, or a direct bill).
  def finished?(line)
    line.to_do_quantity <= 0 && live_claims(line).all? { _1.job_id.nil? || job(_1).status == "completed" }
  end

  def finished_count = @lines.count { finished?(_1) }
  def line_count = @lines.size

  # Closed once every line is done or not going ahead (a quote with no lines never closes).
  def all_finished? = @lines.any? && @lines.all? { finished?(_1) }

  # "2 of 3 done"
  def done_label = "#{finished_count} of #{line_count} done"

  # Lines added on site to the quote's live jobs, with what's been billed for each.
  def added
    @added ||= @job_lines.select { _1.claim.nil? && job_by_id(_1.job_id)&.status != "cancelled" }.map do |job_line|
      bill = sent_finals.find { _1.job_line_item_id == job_line.id }
      Added.new(line: job_line, job: job_by_id(job_line.job_id), billed_cents: (bill_net(bill) if bill), invoice: bill&.invoice)
    end
  end

  # --- Money --------------------------------------------------------------------------------

  def totals
    @totals ||= begin
      approved = with_tax(@lines.map { [ ledger.kept_value_cents(_1) - quote_part(_1), _1.taxable ] })
      dropped = with_tax(@lines.map { [ value(_1, _1.not_going_ahead_quantity), _1.taxable ] })
      short = with_tax(@lines.map { [ value(_1, shortfall_quantity(_1)), _1.taxable ] })
      billed = billed_cents
      summary = ledger.summary
      Totals.new(approved:, not_going_ahead: dropped, shortfall: short, billed:, over_billed: summary[:over_billed], owed: summary[:owed], deposits: nil,
                 still_expected: [ approved - dropped - short - billed, 0 ].max)
    end
  end

  # What the client is still expected to pay for this quote's work, with tax: the figure PAY-07
  # caps deposits with (less deposits not yet applied) and QTE-10 and JOB-10 build on.
  def still_expected_cents = totals.still_expected

  def ledger = @ledger ||= BillingLedger.new(quote:)

  private

  def quote_totals = @quote_totals ||= quote.totals

  def job(claim) = @jobs[claim.job_id] || claim.job
  def job_by_id(id) = @jobs[id]

  def live_claims(line) = @claims.select { _1.quote_line_item_id == line.id && live?(_1) }

  def live?(claim)
    return job(claim).status != "cancelled" if claim.job_id

    claim.invoice_line_item && !claim.invoice_line_item.invoice.void?
  end

  def parts_of(line)
    parts = live_claims(line).map { part_for(_1) }
    parts << Part.new(state: :to_do, quantity: line.to_do_quantity, on: nil, invoice: nil, of: nil, note: nil) if line.to_do_quantity.positive?
    if line.not_going_ahead?
      parts << Part.new(state: :not_going_ahead, quantity: line.not_going_ahead_quantity.to_d, on: nil, invoice: nil, of: nil, note: line.not_going_ahead_note)
    end
    merge(parts.reject { _1.quantity.zero? && _1.state != :not_going_ahead }).sort_by { STATES.index(_1.state) }
  end

  def part_for(claim)
    return direct_part(claim) unless claim.job_id

    job = job(claim)
    if job.open?
      on = next_visits[job.id]
      return Part.new(state: on ? :booked : :to_do, quantity: claim.quantity.to_d, on:, invoice: nil, of: nil, note: nil)
    end
    job_line = claim.job_line_item
    done = job_line ? job_line.quantity.to_d : claim.quantity.to_d
    of = claim.quantity.to_d if done < claim.quantity.to_d
    bill = job_line && sent_finals.find { _1.job_line_item_id == job_line.id }
    if bill
      Part.new(state: :billed, quantity: done, on: nil, invoice: bill.invoice, of:, note: nil)
    else
      Part.new(state: :done, quantity: done, on: job.completed_at&.in_time_zone(@business.time_zone)&.to_date, invoice: nil, of:, note: nil)
    end
  end

  # PAY-06's direct billing: done and billed with no job. Billed once its invoice went out.
  def direct_part(claim)
    invoice = claim.invoice_line_item.invoice
    return Part.new(state: :billed, quantity: claim.quantity.to_d, on: nil, invoice:, of: nil, note: nil) if invoice.sent_at

    Part.new(state: :done, quantity: claim.quantity.to_d, on: invoice.created_at.in_time_zone(@business.time_zone).to_date, invoice: nil, of: nil, note: nil)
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

  # Progress billed on a line (directly, or on its jobs' lines) that went out and isn't credited yet.
  def progress_held(line)
    ids = live_claims(line).filter_map(&:job_line_item_id)
    ledger.progress.select { _1.invoice.sent_at && (_1.quote_line_item_id == line.id || ids.include?(_1.job_line_item_id)) }.sum { ledger.remaining_cents(_1) }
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

  # Final bills of this quote's work on invoices that went out (not void, not drafts).
  def sent_finals = @sent_finals ||= ledger.finals.select { _1.invoice.sent_at }

  # Final bills, each after its share of its invoice's quote discount, with each invoice's tax;
  # plus progress that went out and isn't credited yet, with its tax.
  def billed_cents
    finals = sent_finals.group_by(&:invoice).sum do |invoice, bills|
      nets = bills.to_h { [ _1, bill_net(_1) ] }
      net = nets.values.sum
      next net if invoice.prices_include_tax

      net + nets.each_with_object(Hash.new(0)) { |(bill, cents), base| rates_of(bill).each { base[_1] += cents } }.sum { |rate, base| round(base * rate.percent.to_d / 100) }
    end
    progress = ledger.progress.select { _1.invoice.sent_at }.sum { [ ledger.charged_with_tax(_1) - ledger.credited_with_tax(_1), 0 ].max }
    finals + progress
  end

  # A final bill's net: its subtotal after its line share, less its part of the quote discount its
  # invoice applied, shared over the invoice's final bills taxed alike by their subtotals.
  def bill_net(bill)
    (@bill_nets ||= {})[bill.id] ||= begin
      invoice = bill.invoice
      group = BillingLedger.group(rates_of(bill))
      share = invoice.share_parts.select { BillingLedger.group(_1.first) == group }.sum { _2.cents }
      subtotal = BillingLedger.subtotal_cents(bill, invoice.currency)
      if share.positive?
        alike = invoice.line_items.select { _1.final && BillingLedger.group(rates_of(_1)) == group }
        weights = alike.to_h { [ _1.id, [ BillingLedger.subtotal_cents(_1, invoice.currency), 0 ].max ] }
        subtotal - BillingLedger.largest_remainder(share, weights).fetch(bill.id, 0)
      else
        subtotal
      end
    end
  end

  def rates_of(bill) = bill.taxable ? (bill.own_tax_rate_list || bill.invoice.tax_rate_list) : []

  def round(value) = value.to_d.round(0, Money::ROUNDING).to_i
end
