# QTE-10: a quote valued on PAY-08's base, as QTE-09's Approved and PAY-08's discount base read it:
# work completed or billed keeps the price it had when a change order changed its line's price
# (stored on its claim, `kept_unit_price_cents` and `kept_discount_percent`), the rest is at the
# line's current price. Until a change order changes a price nothing is kept, and the totals are
# the quote's own, to the cent.
#
#   KeptPrices.new(quote).totals   # Pricing::DocumentTotals, lines in the quote's order
#
# A kept claim counts while its work is kept: its job completed, or its direct bill not void. Each
# line is one priced row (quantity 1 at its gross), so the quote's discount and tax spread over it
# as the quote spreads them; quantities at the same price and percent are priced together, so a
# line nobody changed rounds as it always did.
class KeptPrices
  attr_reader :quote

  # claims: the quote's claims with a kept price, already loaded (QuoteProgress has them).
  def initialize(quote, claims: nil)
    @quote = quote
    @claims = claims
  end

  def self.kept?(claim)
    return false if claim.kept_unit_price_cents.nil?
    return claim.job&.status == "completed" if claim.job_id

    claim.invoice_line_item.present? && claim.invoice_line_item.invoice_status != "void"
  end

  # { quote line id => [claims] } with a kept price that counts.
  def kept
    @kept ||= begin
      claims = @claims || JobClaim.where(quote_line_item_id: quote.line_items.map(&:id)).where.not(kept_unit_price_cents: nil).includes(:job, :invoice_line_item).to_a
      claims.select { self.class.kept?(_1) }.group_by(&:quote_line_item_id)
    end
  end

  def any? = kept.any?

  def totals
    @totals ||= if kept.empty?
      quote.totals
    else
      rates = quote.tax_rate_list
      Pricing::DocumentTotals.new(currency: quote.currency, discount: quote.pricing_discount, prices_include_tax: quote.prices_include_tax,
                                  lines: quote.current_line_items.map { pricing_line(_1, rates) })
    end
  end

  # A line's value after its own discount, before the quote's (what PAY-08 shares the quote's
  # discount by): the kept quantities at their prices, the rest at the current price.
  def line_cents(line)
    gross, off = gross_and_off(line)
    [ gross - off, 0 ].max
  end

  # The price and percent a claim's work is valued at: kept, or its line's current.
  def self.price_of(claim, line)
    return [ line.unit_price_cents.to_i, (line.discount_percent.to_d if line.discount_kind == "percent") ] unless claim.kept_unit_price_cents

    [ claim.kept_unit_price_cents.to_i, (claim.kept_discount_percent.to_d if claim.kept_discount_percent.to_d.positive?) ]
  end

  private

  def pricing_line(line, rates)
    return line.to_pricing(rates) unless kept.key?(line.id)

    gross, off = gross_and_off(line)
    Pricing::Line.new(quantity: 1, unit_price: Money.new(gross, quote.currency),
                      discount: (Pricing::Discount.amount(Money.new(off, quote.currency)) if off.positive?), tax_rates: line.taxable ? rates : [])
  end

  # [gross cents, its own discount cents] for a line: quantities grouped by price and percent.
  def gross_and_off(line)
    current = [ line.unit_price_cents.to_i, (line.discount_percent.to_d if line.discount_kind == "percent") ]
    groups = Hash.new(0)
    claims = kept.fetch(line.id, [])
    claims.each { groups[self.class.price_of(_1, line)] += _1.quantity.to_d }
    groups[current] += [ line.quantity.to_d - claims.sum { _1.quantity.to_d }, 0 ].max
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
