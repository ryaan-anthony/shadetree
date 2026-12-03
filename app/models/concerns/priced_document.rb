# What a priced document shares (quotes, jobs and invoices): its tax rates, its totals from
# Pricing::DocumentTotals (PLT-08), and the *_cents total columns, a cache for lists refreshed on
# every save. The including model has `currency`, `tax_rates` (jsonb), `prices_include_tax`, the
# discount columns (HasDiscount) and `line_items` whose class includes DocumentLine.
module PricedDocument
  extend ActiveSupport::Concern

  included do
    include HasMoney
    include HasDiscount

    validate :tax_rates_are_valid
    # #586: a draft saved before one rate per name (County at 13% and 14%) is saved with one.
    before_validation(if: -> { open_draft? && doubled_tax_rates.any? }) { self.tax_rate_list = tax_rate_list }
    before_save :cache_totals
  end

  def discount_currency = currency

  # #586: a draft never charges two rates of one name (TaxRate.one_per_name keeps the current
  # one); a sent document charges what it was sent with.
  def tax_rate_list
    list = stored_tax_rate_list
    open_draft? && doubled_tax_rates(list).any? ? TaxRate.one_per_name(list) : list
  end

  def stored_tax_rate_list = tax_rates.map { Pricing::TaxRate.new(name: _1["name"], percent: _1["percent"]) }

  # #586: the stored rates sharing a name with another, by name ({ "County" => [13%, 14%] }).
  def doubled_tax_rates(list = stored_tax_rate_list)
    list.group_by { _1.name.downcase }.values.select(&:many?).to_h { [ _1.first.name, _1 ] }
  end

  # Quotes and invoices being built; a job keeps what it was given.
  def open_draft? = respond_to?(:editable?) && !is_a?(Job) && editable?

  # Replaces the document's tax rates with these (name/percent pairs or Pricing::TaxRate).
  def tax_rate_list=(rates)
    self.tax_rates = Array(rates).map { |rate| { "name" => rate.name.to_s, "percent" => rate.percent.to_d.to_s("F") } }.uniq
  end

  def totals
    Pricing::DocumentTotals.new(currency:, discount: pricing_discount, prices_include_tax:,
                                lines: current_line_items.map { _1.to_pricing(tax_rate_list) })
  end

  # #289: whether the total is worth sending without asking: more than zero (a $0.00 total or
  # a credit needs someone to confirm it; ZeroTotalGuard asks, automations leave a draft).
  def sendable_total? = totals.total.positive?

  # Lines as a builder sees them: in order, without ones being removed.
  def current_line_items = line_items.reject(&:marked_for_destruction?).sort_by { [ _1.position, _1.id || 0 ] }

  def subtotal = Money.new(subtotal_cents, currency)
  def total = Money.new(total_cents, currency)

  # The *_cents cache columns for these totals.
  def cached_totals(result = totals)
    { subtotal_cents: result.subtotal.cents, discount_total_cents: (result.discount + Money.sum(result.lines.map(&:discount), currency)).cents,
      tax_cents: result.tax_total.cents, total_cents: result.total.cents }
  end

  private

  def cache_totals = assign_attributes(cached_totals)

  def tax_rates_are_valid
    return errors.add(:tax_rates, "must be a list") unless tax_rates.is_a?(Array)

    tax_rate_list
  rescue ArgumentError, TypeError
    errors.add(:tax_rates, "must each have a name and a percent from 0 to 100")
  end
end
