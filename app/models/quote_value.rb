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

  def initialize(quote, jobs: nil, rest: true)
    @quote = quote
    @jobs = (jobs || quote.jobs.where.not(status: "cancelled").includes(:line_items).to_a).sort_by { [ _1.id || Float::INFINITY ] }
    @rest = rest
    @quote_lines = quote.line_items.to_a
    lines = @jobs.flat_map(&:current_line_items)
    ids = lines.filter_map(&:id)
    @claimed = ids.any? ? JobClaim.where(job_line_item_id: ids).pluck(:job_line_item_id, :quote_line_item_id).to_h : {}
    @by_id = @quote_lines.index_by(&:id)
  end

  def totals_for(job) = parts.fetch(job_key(job))
  def rest_totals = parts[:rest]

  # Every part's total with tax: what the quote's work will bill, as it stands.
  def total_cents = parts.values.sum { _1.total.cents }

  # #505: how much more a job's items come to than its quote approved for the same work, before tax
  # and the quote's discount (lines added on site, prices raised).
  def above_quote_cents(job)
    approved = job.current_line_items.sum { |line| (quote_line = quote_line_of(line)) ? approved_cents(quote_line, line.quantity.to_d, line_share(line)) : 0 }
    [ totals_for(job).subtotal.cents - approved, 0 ].max
  end

  private

  def job_key(job) = [ :job, job.id || job.object_id ]
  def quote_line_of(line) = line.id && @by_id[@claimed[line.id]]

  # What the quote approved for this much of a line: its price, less its discount.
  def approved_cents(quote_line, quantity, share)
    gross = round(quantity * quote_line.unit_price_cents.to_i)
    off = quote_line.discount_kind == "percent" ? round(gross * quote_line.discount_percent.to_d / 100) : share
    [ gross - off, 0 ].max
  end

  # The quote line's quantity not in a live job: to do, or billed straight from the quote.
  def rest_quantity(quote_line)
    return 0 unless @rest

    @in_jobs ||= JobClaim.live.where(quote_line_item_id: @quote_lines.map(&:id)).where.not(job_id: nil).group(:quote_line_item_id).sum(:quantity)
    [ quote_line.quantity.to_d - @in_jobs.fetch(quote_line.id, 0).to_d, 0 ].max
  end

  # Each job line's (and the rest's) part of its quote line's fixed discount, by quantity.
  def line_shares
    @line_shares ||= @quote_lines.select { _1.discount_kind == "amount" && _1.quantity.to_d.positive? }.each_with_object({}) do |quote_line, shares|
      weights = @jobs.flat_map(&:current_line_items).select { quote_line_of(_1) == quote_line }.to_h { [ _1.object_id, _1.quantity.to_d ] }
      weights[:rest] = rest_quantity(quote_line)
      weights[:unused] = [ quote_line.quantity.to_d - weights.values.sum, 0 ].max
      shares[quote_line.id] = BillingLedger.largest_remainder([ quote_line.discount_amount_cents.to_i, 0 ].max, weights)
    end
  end

  def line_share(line) = (quote_line = quote_line_of(line)) ? line_shares.dig(quote_line.id, line.object_id).to_i : 0
  def rest_share(quote_line) = line_shares.dig(quote_line.id, :rest).to_i

  # The quote's discount by part, by the quoted value each holds.
  def discount_shares
    @discount_shares ||= begin
      whole = quote.discount_kind.in?(%w[amount percent]) ? quote.totals : nil
      if whole.nil? || !whole.discount.positive?
        {}
      else
        weights = @jobs.to_h do |job|
          [ job_key(job), job.current_line_items.sum { |line| (quote_line = quote_line_of(line)) ? approved_cents(quote_line, line.quantity.to_d, line_share(line)) : 0 } ]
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
      list.to_h do |key, (lines, discount, rates_inclusive)|
        totals = Pricing::DocumentTotals.new(currency: quote.currency, lines:, discount:, prices_include_tax: rates_inclusive, prior: prior.transform_values(&:dup))
        totals.taxes.each do |tax|
          prior[tax.rate] = [ prior[tax.rate][0] + tax.base, prior[tax.rate][1] + tax.amount ]
        end
        [ key, totals ]
      end
    end
  end

  def job_part(job)
    lines = job.current_line_items.map do |line|
      share = line_share(line)
      line.to_pricing(job.tax_rate_list).with(share: (Money.new(share, quote.currency) if share.positive?))
    end
    [ lines, discount_for(job_key(job)) || job.pricing_discount, job.prices_include_tax ]
  end

  def rest_part
    rates = quote.tax_rate_list
    lines = @quote_lines.filter_map do |quote_line|
      quantity = rest_quantity(quote_line)
      next unless quantity.positive?

      share = rest_share(quote_line)
      priced = quote_line.to_pricing(rates)
      Pricing::Line.new(quantity:, unit_price: priced.unit_price, tax_rates: priced.tax_rates, discount: (priced.discount if quote_line.discount_kind == "percent"),
                        share: (Money.new(share, quote.currency) if share.positive?))
    end
    [ lines, discount_for(:rest), quote.prices_include_tax ]
  end

  def discount_for(key)
    return if discount_shares.empty?

    Pricing::Discount.amount(Money.new(discount_shares.fetch(key, 0), quote.currency))
  end

  def round(value) = value.to_d.round(0, Money::ROUNDING).to_i
end
