# QTE-10: a quote valued on PAY-08's base, as QTE-09's Approved and PAY-08's discount base read it
# (ADR 0031's amendment): work completed or billed keeps the price it had, the rest is at the line's
# price. Until a change order changes a price nothing differs, and the totals are the quote's own,
# to the cent.
#
#   KeptPrices.new(quote).totals                              # the quote as it stands
#   KeptPrices.new(quote, lines: order.current_line_items,    # a change order's proposal, as it
#                  discount: order.pricing_discount, proposal: true).totals  # would apply
#
# The price a claim's work keeps: the one stored on it when a change order changed its line's price
# (`kept_unit_price_cents`, `kept_discount_percent`), else the quote line's current price. A claim's
# work is kept while its job is completed, its direct bill isn't void, or (a job reopened after a
# price change) its job line still carries the stored price. For a proposal, an open job's work
# takes the new price (the change reprices open jobs), so only completed and billed work is kept.
#
# Each line is one priced row (quantity 1 at its gross), so the quote's discount and tax spread over
# it as the quote spreads them; quantities at the same price and percent are priced together, so a
# line nobody changed rounds as it always did.
class KeptPrices
  attr_reader :quote

  # claims: the quote's claims, already loaded (with job, job_line_item and invoice_line_item);
  # lines: the lines to value (the quote's, or a change order's proposed lines); discount: the
  # quote discount to apply with them.
  def initialize(quote, claims: nil, lines: nil, discount: :quote, proposal: false)
    @quote = quote
    @claims = claims
    @lines = lines
    @discount = discount
    @proposal = proposal
  end

  def totals
    @totals ||= if kept.empty? && @lines.nil?
      quote.totals
    else
      rates = quote.tax_rate_list
      Pricing::DocumentTotals.new(currency: quote.currency, discount: @discount == :quote ? quote.pricing_discount : @discount,
                                  prices_include_tax: quote.prices_include_tax, lines: value_lines.map { pricing_line(_1, rates) })
    end
  end

  # How much of a line keeps a price other than its own: [quantity, [[price, percent], ...]].
  def kept_of(line)
    claims = kept.fetch(source_id(line), []).reject { |_, price, percent| [ price, percent ] == own_price(line) }
    [ claims.sum { _1.first.quantity.to_d }, claims.map { [ _2, _3 ] }.uniq ]
  end

  # How much of a line is kept at any price (done or billed): what a new price can't reach.
  def kept_quantity(line) = kept.fetch(source_id(line), []).sum { _1.first.quantity.to_d }

  # Whether a claim's work keeps its price (see above).
  def kept_claim?(claim)
    return claim.invoice_line_item.present? && claim.invoice_line_item.invoice_status != "void" unless claim.job_id

    job = claim.job
    return false if job.nil? || job.status == "cancelled"
    return true if job.status == "completed"
    return false if @proposal

    claim.kept_unit_price_cents && claim.job_line_item&.unit_price_cents.to_i == claim.kept_unit_price_cents
  end

  private

  def value_lines = @lines || quote.current_line_items
  def current_lines = @current_lines ||= quote.line_items.index_by(&:id)

  # The quote line a line values: itself, or the one a change order's line changes.
  def source_id(line) = line.is_a?(QuoteLineItem) ? line.id : line.try(:quote_line_item_id)

  # { quote line id => [[claim, price, percent]] } for the work that keeps a price.
  def kept
    @kept ||= begin
      claims = @claims || JobClaim.where(quote_line_item_id: current_lines.keys).includes(:job, :job_line_item, :invoice_line_item).to_a
      claims.select { kept_claim?(_1) }.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |claim, by_line|
        current = current_lines[claim.quote_line_item_id] or next
        price = claim.kept_unit_price_cents ? [ claim.kept_unit_price_cents.to_i, (claim.kept_discount_percent.to_d if claim.kept_discount_percent.to_d.positive?) ] : own_price(current)
        by_line[claim.quote_line_item_id] << [ claim, *price ]
      end
    end
  end

  def own_price(line) = [ line.unit_price_cents.to_i, (line.discount_percent.to_d if line.discount_kind == "percent") ]

  def pricing_line(line, rates)
    return line.to_pricing(rates) if kept.fetch(source_id(line), []).all? { |_, price, percent| [ price, percent ] == own_price(line) }

    gross, off = gross_and_off(line)
    Pricing::Line.new(quantity: 1, unit_price: Money.new(gross, quote.currency),
                      discount: (Pricing::Discount.amount(Money.new(off, quote.currency)) if off.positive?), tax_rates: line.taxable ? rates : [])
  end

  # [gross cents, its own discount cents] for a line: quantities grouped by price and percent.
  def gross_and_off(line)
    groups = Hash.new(0)
    claims = kept.fetch(source_id(line), [])
    claims.each { |claim, price, percent| groups[[ price, percent ]] += claim.quantity.to_d }
    groups[own_price(line)] += [ line.quantity.to_d - claims.sum { _1.first.quantity.to_d }, 0 ].max
    gross = 0
    off = 0
    groups.each do |(price, percent), quantity|
      cents = round(quantity * price)
      gross += cents
      off += round(cents * percent / 100) if percent
    end
    off += line.discount_amount_cents.to_i if line.discount_kind == "amount"
    [ gross, off.clamp(0, [ gross, 0 ].max) ]
  end

  def round(value) = value.to_d.round(0, Money::ROUNDING).to_i
end
