# #507: what a quote's work will bill, part by part: each live job's Value, and the work not in a
# job (still to do, or billed straight from the quote). The parts add up to the quote's total while
# the work is as quoted, to the cent:
#
# - a line's fixed discount d is split over the parts by quantity, and the quote's discount D (a
#   percent one in dollars, as PAY-08 counts it) by quoted value, each by largest remainder
#   (BillingLedger.largest_remainder); what nobody holds (a shortfall) is left unused;
# - tax is rounded on the running total, part by part (as PAY-08's invoices do), so the parts'
#   tax adds up to the tax on their sum.
#
# Work added on site, or priced above the quote, adds to its job's Value and takes no discount.
# #642 (D2): a line the client hasn't approved (QuoteChangeOrder.held_job_line_ids) isn't billed,
# so it adds nothing to its job's Value until they do (`held?`; the job page shows its amount).
# Work marked not going ahead (QTE-09) isn't a part. QTE-09's Still expected is PAY-08's own
# forward figure (QuoteProgress#forward_cents); it uses this sum for what work not going ahead and
# a shortfall come to (`dropped:`, `booked:`). Work added on site takes no share of the quote's
# discount: a job's share is spread over its quote-tied lines only.
# Recurring quotes don't share (JOB-10): their jobs keep their own totals.
#
#   value = QuoteValue.for(job)   # the job as it is in memory, with its live siblings
#   value.totals_for(job), value.above_quote_cents(job), QuoteValue.new(quote).total_cents
class QuoteValue
  attr_reader :quote

  # A job's value among its live siblings (a cancelled job, alone).
  def self.for(job)
    return unless job.quote && !job.quote.recurring?

    jobs = job.status == "cancelled" ? [ job ] : job.quote.jobs.where.not(status: "cancelled").where.not(id: job.id).includes(:line_items).to_a + [ job ]
    new(job.quote, jobs:, rest: job.status != "cancelled")
  end

  # QTE-09 works out what work not going ahead and a shortfall are worth as differences of this
  # sum: `dropped: true` counts work marked not going ahead as still to do; `booked: true` values a
  # completed job's lines at what they booked rather than what was done.
  def initialize(quote, jobs: nil, rest: true, dropped: false, booked: false)
    @quote = quote
    @jobs = (jobs || quote.jobs.where.not(status: "cancelled").includes(:line_items).to_a).sort_by { [ _1.id || Float::INFINITY ] }
    @rest = rest
    @dropped = dropped
    @booked = booked
    @quote_lines = quote.line_items.to_a
    lines = @jobs.flat_map(&:current_line_items)
    ids = lines.filter_map(&:id)
    claims = ids.any? ? JobClaim.where(job_line_item_id: ids).pluck(:job_line_item_id, :quote_line_item_id, :quantity, :kept_unit_price_cents, :kept_discount_percent) : []
    @claimed = claims.to_h { [ _1, _2 ] }
    @claim_quantity = claims.to_h { [ _1, _3 ] }
    # QTE-10: a completed job's work keeps the price it had when a change order changed its line's.
    @kept = claims.select { _4 }.to_h { [ _1, [ _4, _5 ] ] }
    @by_id = @quote_lines.index_by(&:id)
    @held = QuoteChangeOrder.held_job_line_ids(ids)
  end

  def held?(line) = line.id.present? && @held.include?(line.id)

  def totals_for(job) = parts.fetch(job_key(job))
  def rest_totals = parts[:rest]

  # Every part's total with tax: what the quote's work will bill, as it stands.
  def total_cents = parts.values.sum { _1.total.cents }

  # #505: how much more a job's items come to than its quote approved for the same work, before tax
  # and the quote's discount (lines added on site, prices raised).
  def above_quote_cents(job)
    approved = job.current_line_items.sum { |line| (quote_line = quote_line_of(line)) ? approved_cents(quote_line, quantity_of(line), approved_share(line, quote_line), kept_of(line, job)) : 0 }
    [ totals_for(job).subtotal.cents - approved, 0 ].max
  end

  private

  def job_key(job) = [ :job, job.id || job.object_id ]
  def quote_line_of(line) = line.id && @by_id[@claimed[line.id]]

  # What the quote approved for this much of a line: its price, less its discount (`share`, its
  # part of the line's discount, when it's known; else a percent worked out on it).
  # QTE-10: `kept` ([price, percent]) is the price a completed job's work kept through a change order.
  def approved_cents(quote_line, quantity, share, kept = nil)
    if kept
      gross = round(quantity * kept[0].to_i)
      off = kept[1].to_d.positive? ? round(gross * kept[1].to_d / 100) : (quote_line.discount_kind == "amount" ? share.to_i : 0)
      return [ gross - off, 0 ].max
    end

    gross = round(quantity * quote_line.unit_price_cents.to_i)
    off = share || (quote_line.discount_kind == "percent" ? round(gross * quote_line.discount_percent.to_d / 100) : 0)
    [ gross - off, 0 ].max
  end

  # Kept while its job is completed, or reopened with the kept price still on its line (KeptPrices).
  def kept_of(line, job)
    kept = line.id && @kept[line.id] or return
    kept if job.status == "completed" || (job.status != "cancelled" && line.unit_price_cents.to_i == kept[0].to_i)
  end

  # A job line's part of its quote line's discount, for what the quote approved: its share, unless
  # its price or percent changed on the job (then the quote's percent on the quote's price).
  def approved_share(line, quote_line)
    return line_share(line) unless quote_line.discount_kind == "percent"

    line_share(line) if takes_percent?(line, quote_line) && line.unit_price_cents.to_i == quote_line.unit_price_cents.to_i
  end

  # A job line still carrying its quote line's percent: it takes a share of the line's discount.
  def takes_percent?(line, quote_line) = quote_line.discount_kind == "percent" && line.discount_kind == "percent" && line.discount_percent.to_d == quote_line.discount_percent.to_d

  # The quote line's quantity not in a live job: to do, or billed straight from the quote. QTE-09:
  # work marked not going ahead isn't in it; like a shortfall, nobody holds it, so its part of the
  # discounts is unused.
  def rest_quantity(quote_line)
    return 0 unless @rest

    @in_jobs ||= JobClaim.live.where(quote_line_item_id: @quote_lines.map(&:id)).where.not(job_id: nil).group(:quote_line_item_id).sum(:quantity)
    [ quote_line.quantity.to_d - @in_jobs.fetch(quote_line.id, 0).to_d - (@dropped ? 0 : quote_line.not_going_ahead_quantity.to_d), 0 ].max
  end

  # A job line's quantity; with `booked`, a completed job's line at what it booked if that's more.
  def quantity_of(line)
    quantity = line.quantity.to_d
    return quantity unless @booked && line.id && (booked = @claim_quantity[line.id]) && @jobs.find { _1.id == line.job_id }&.status == "completed"

    [ quantity, booked.to_d ].max
  end

  # Each job line's (and the rest's) part of its quote line's discount: a fixed one by quantity; a
  # percent one worked out once on the line's whole amount (the parts' amounts, and what nobody
  # holds at the quote's price) and split by amount, so the parts add up to the quote's discount.
  def line_shares
    @line_shares ||= @quote_lines.select { _1.discount_kind.in?(%w[amount percent]) && _1.quantity.to_d.positive? }.each_with_object({}) do |quote_line, shares|
      holders = @jobs.flat_map(&:current_line_items).select { quote_line_of(_1) == quote_line }
      if quote_line.discount_kind == "amount"
        weights = holders.to_h { [ _1.object_id, quantity_of(_1) ] }
        weights[:rest] = rest_quantity(quote_line)
        weights[:unused] = [ quote_line.quantity.to_d - weights.values.sum, 0 ].max
        shares[quote_line.id] = BillingLedger.largest_remainder([ quote_line.discount_amount_cents.to_i, 0 ].max, weights)
      else
        price = quote_line.unit_price_cents.to_i
        weights = holders.select { takes_percent?(_1, quote_line) }.to_h { [ _1.object_id, round(quantity_of(_1) * _1.unit_price_cents.to_i) ] }
        weights[:rest] = round(rest_quantity(quote_line) * price)
        weights[:unused] = round([ quote_line.quantity.to_d - holders.sum { quantity_of(_1) } - rest_quantity(quote_line), 0 ].max * price)
        whole = round([ weights.values.sum, 0 ].max * quote_line.discount_percent.to_d / 100)
        shares[quote_line.id] = BillingLedger.largest_remainder(whole, weights.transform_values { [ _1, 0 ].max })
      end
    end
  end

  def line_share(line) = (quote_line = quote_line_of(line)) ? line_shares.dig(quote_line.id, line.object_id).to_i : 0
  def percent_taker?(line) = (quote_line = quote_line_of(line)) && takes_percent?(line, quote_line)
  def rest_share(quote_line) = line_shares.dig(quote_line.id, :rest).to_i

  # The quote's discount by part, by the quoted value each holds.
  def discount_shares
    @discount_shares ||= begin
      whole = quote.discount_kind.in?(%w[amount percent]) ? KeptPrices.new(quote).totals : nil # QTE-10: PAY-08's base
      if whole.nil? || !whole.discount.positive?
        {}
      else
        weights = @jobs.to_h do |job|
          [ job_key(job), job.current_line_items.sum { |line| (quote_line = quote_line_of(line)) ? approved_cents(quote_line, quantity_of(line), approved_share(line, quote_line), kept_of(line, job)) : 0 } ]
        end
        weights[:rest] = @quote_lines.sum { approved_cents(_1, rest_quantity(_1), rest_share(_1)) }
        weights[:unused] = [ whole.subtotal.cents - weights.values.sum, 0 ].max
        BillingLedger.largest_remainder(whole.discount.cents, weights)
      end
    end
  end

  # Each part's totals, in order (jobs by id, then the rest), tax rounded on the running total.
  def parts
    @parts ||= begin
      prior = Hash.new { |hash, rate| hash[rate] = [ Money.zero(quote.currency), Money.zero(quote.currency) ] }
      list = @jobs.map { [ job_key(_1), job_part(_1) ] }
      list << [ :rest, rest_part ] if @rest
      list.to_h do |key, (lines, discount, rates_inclusive, share)|
        totals = Pricing::DocumentTotals.new(currency: quote.currency, lines:, discount:, share:, prices_include_tax: rates_inclusive, prior: prior.transform_values(&:dup))
        totals.taxes.each do |tax|
          prior[tax.rate] = [ prior[tax.rate][0] + tax.base, prior[tax.rate][1] + tax.amount ]
        end
        [ key, totals ]
      end
    end
  end

  # A job's lines, each with its part of its quote line's discount. The quote's discount for the job
  # (its share by quoted value) comes off as PAY-08's invoices take it, by tax rates (`share:`), in
  # proportion to what its quote-tied lines come to at each set of rates, so work added on site
  # takes none of it (ADR 0031) and the job's subtotal stays before it.
  def job_part(job)
    items = job.current_line_items
    lines = items.map do |line|
      share = line_share(line)
      priced = line.to_pricing(job.tax_rate_list)
      priced = priced.with(discount: nil) if percent_taker?(line) # its share of the line's percent comes as `share`
      priced.with(quantity: Money.decimal(held?(line) ? 0 : quantity_of(line)), share: (Money.new(share, quote.currency) if share.positive?))
    end
    return [ lines, job.pricing_discount, job.prices_include_tax, nil ] if discount_shares.empty?

    off = discount_shares.fetch(job_key(job), 0)
    weights = Hash.new(0)
    items.each_with_index { |line, i| weights[BillingLedger.group(lines[i].tax_rates)] += [ net_cents(lines[i]), 0 ].max if quote_line_of(line) }
    parts = off.positive? ? BillingLedger.largest_remainder(off, weights).reject { _2.zero? }.map { |rates, cents| [ rates, Money.new(cents, quote.currency) ] } : nil
    [ lines, nil, job.prices_include_tax, parts ]
  end

  # A priced line's amount after its own discount and share, in cents.
  def net_cents(priced)
    gross = round(priced.quantity * priced.unit_price.cents)
    off = priced.discount ? (priced.discount.percent? ? round(gross * priced.discount.value / 100) : priced.discount.value.cents) : 0
    gross - [ off + priced.share&.cents.to_i, gross ].min
  end

  def rest_part
    rates = quote.tax_rate_list
    lines = @quote_lines.filter_map do |quote_line|
      quantity = rest_quantity(quote_line)
      next unless quantity.positive?

      share = rest_share(quote_line)
      priced = quote_line.to_pricing(rates)
      Pricing::Line.new(quantity:, unit_price: priced.unit_price, tax_rates: priced.tax_rates, share: (Money.new(share, quote.currency) if share.positive?))
    end
    [ lines, discount_for(:rest), quote.prices_include_tax ]
  end

  def discount_for(key)
    return if discount_shares.empty?

    Pricing::Discount.amount(Money.new(discount_shares.fetch(key, 0), quote.currency))
  end

  def round(value) = value.to_d.round(0, Money::ROUNDING).to_i
end
