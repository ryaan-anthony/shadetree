# PLT-28: what a builder's browser needs to work out its totals as you type (pricing.js), beside
# what it reads from the lines and the discount fields: the document's tax rates, an invoice's
# rates and quote-discount share per line, its credits, its applied quote discount by rates, the
# tax on earlier invoices, and its deposits. These change only with a save, whose answer then
# replaces this (and its figures win).
module BuilderPricingHelper
  def builder_pricing(document)
    rates = {}
    key = lambda do |rate|
      percent = rate.percent.to_d.to_s("F").sub(/\.0\z/, "")
      "#{rate.name}|#{percent}".tap { rates[_1] = { name: rate.name, percent: } }
    end
    currency = Money.currency(document.currency)
    lines = document.current_line_items.select { _1.respond_to?(:own_tax_rate_list) && _1.own_tax_rate_list }
    credits = document.respond_to?(:pre_tax_credits) ? document.pre_tax_credits : []
    {
      currency: { symbol: currency.symbol, exponent: currency.exponent },
      pricesIncludeTax: document.prices_include_tax.present?,
      taxRates: document.tax_rate_list.map(&key),
      lineRates: lines.to_h { [ _1.key, _1.own_tax_rate_list.map(&key) ] },
      lineShares: document.current_line_items.select { _1.respond_to?(:discount_share_cents) && _1.discount_share_cents.to_i.positive? }.to_h { [ _1.key, _1.discount_share_cents.to_s ] },
      share: (document.respond_to?(:share_parts) ? document.share_parts : []).map { |part_rates, amount| [ part_rates.map(&key), amount.cents.to_s ] },
      prior: (document.respond_to?(:prior_tax) ? document.prior_tax : {}).to_h { |rate, (base, tax)| [ key.(rate), [ base.cents.to_s, tax.cents.to_s ] ] },
      credits: credits.map do |credit|
        line = credit.to_pricing
        { label: credit.label, quantity: line.quantity.to_s("F"), unitPrice: line.unit_price.cents.to_s, taxRates: line.tax_rates.map(&key),
          fixedTax: line.fixed_tax.to_h { [ key.(_1), _2.cents.to_s ] }, amount: credit.amount.cents.to_s }
      end,
      afterTax: (document.respond_to?(:after_tax_credits) ? document.after_tax_credits : []).map { { label: _1.label, sign: _1.take_back? ? "+" : "−", amount: _1.amount.cents.to_s, signed: _1.signed_amount.cents.to_s } },
      chargeBack: (document.respond_to?(:quote_discount_charge_back) ? document.quote_discount_charge_back.cents : 0).to_s,
      rates:
    }
  end
end
