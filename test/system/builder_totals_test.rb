require "application_system_test_case"

# PLT-28 (owner, 2026-12-19; bug #728): a builder's totals keep up with typing, worked out in the
# browser (app/javascript/pricing.js) with the server's rules, before the save returns; the saved
# figures win. The browser's figures must be the server's: each case below runs through both
# Pricing::DocumentTotals and pricing.js. Send is under the total, and in a bar on a phone.
class BuilderTotalsTest < ApplicationSystemTestCase
  STATE = Pricing::TaxRate.new(name: "State", percent: "6.25")
  COUNTY = Pricing::TaxRate.new(name: "County", percent: "1")
  ODD = Pricing::TaxRate.new(name: "Odd", percent: "7.375")

  setup do
    @business = businesses(:one)
    @quote = Tenancy.with_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      Quote.start(client:).tap do
        _1.sync_line_items([ { "key" => "a", "name" => "Mowing", "quantity" => "2", "unit_price" => "45", "taxable" => "0" } ])
        _1.save!
      end
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email)
    assert_text "Home"
  end

  def key(rate) = "#{rate.name}|#{rate.percent.to_d.to_s("F").sub(/\.0\z/, "")}"
  def money(cents) = Money.new(cents, "USD")
  def discount(spec) = spec && (spec[0] == :percent ? Pricing::Discount.percent(spec[1]) : Pricing::Discount.amount(money(spec[1])))

  # One case through both: { lines: [{ q:, p:, d:, r:, share:, credit:, fixed: }], discount:, incl:, share:, prior: }
  def both(spec)
    ruby_lines = spec[:lines].map do |line|
      Pricing::Line.new(quantity: line[:q], unit_price: money(line[:p]), discount: discount(line[:d]), tax_rates: Array(line[:r]),
                        share: (money(line[:share]) if line[:share]), credit: line[:credit] || false, fixed_tax: line[:fixed]&.transform_values { money(_1) })
    end
    ruby = Pricing::DocumentTotals.new(currency: "USD", lines: ruby_lines, discount: discount(spec[:discount]), prices_include_tax: spec[:incl] || false,
                                       share: Array(spec[:share]).map { |rates, cents| [ rates, money(cents) ] }, prior: spec[:prior]&.transform_values { |base, tax| [ money(base), money(tax) ] })
    rates = (spec[:lines].flat_map { Array(_1[:r]) } + Array(spec[:share]).flat_map(&:first) + Array(spec[:prior]&.keys)).uniq
    input = {
      lines: spec[:lines].map do |line|
        { quantity: line[:q], unitPrice: line[:p].to_s, taxRates: Array(line[:r]).map { key(_1) }, share: line[:share].to_s.presence || "0", credit: line[:credit] || false,
          discount: (line[:d] && { kind: line[:d][0].to_s, value: line[:d][1].to_s }), fixedTax: line[:fixed]&.transform_keys { key(_1) }&.transform_values(&:to_s) }
      end,
      discount: spec[:discount] && { kind: spec[:discount][0].to_s, value: spec[:discount][1].to_s },
      pricesIncludeTax: spec[:incl] || false,
      share: Array(spec[:share]).map { |part_rates, cents| [ part_rates.map { key(_1) }, cents.to_s ] },
      prior: Array(spec[:prior]).to_h { |rate, (base, tax)| [ key(rate), [ base.to_s, tax.to_s ] ] },
      rates: rates.to_h { [ key(_1), _1.percent.to_d.to_s("F").sub(/\.0\z/, "") ] }
    }
    browser = JSON.parse(evaluate_async_script(<<~JS, input.to_json))
      const done = arguments[arguments.length - 1]
      import("pricing").then((pricing) => {
        const out = pricing.documentTotals(JSON.parse(arguments[0]))
        done(JSON.stringify(out, (_, value) => typeof value === "bigint" ? value.toString() : value))
      }).catch((error) => done(JSON.stringify({ error: String(error) })))
    JS
    expected = { "subtotal" => ruby.subtotal.cents.to_s, "discount" => ruby.discount.cents.to_s, "share" => ruby.share.cents.to_s,
                 "creditTotal" => ruby.credit_total.cents.to_s, "charged" => ruby.charged.cents.to_s,
                 "lines" => ruby.lines.map { _1.subtotal.cents.to_s }, "taxes" => ruby.taxes.map { [ key(_1.rate), _1.base.cents.to_s, _1.amount.cents.to_s ] } }
    actual = browser.slice(*%w[subtotal discount share creditTotal charged]).merge("lines" => Array(browser["lines"]).map { _1["subtotal"] },
                                                                                   "taxes" => Array(browser["taxes"]).map { [ _1["key"], _1["base"], _1["amount"] ] })
    assert_equal expected, actual, "#{spec.inspect} (browser said #{browser["error"]})"
  end

  test "the browser's totals are the server's" do
    visit edit_admin_quote_path(@quote)
    assert_selector "#quote_totals"
    # Percent and amount discounts, on lines and the document, spread with leftover cents.
    both(lines: [ { q: "3", p: 8_500, d: [ :percent, "10" ], r: [ STATE ] }, { q: "1", p: 12_000, r: [ STATE, COUNTY ] }, { q: "0.333", p: 1, r: [ ODD ] } ],
         discount: [ :amount, 5_000 ])
    both(lines: [ { q: "1", p: 9_999, d: [ :amount, 333 ], r: [ STATE ] }, { q: "2.5", p: 1_995, r: [ COUNTY ] } ], discount: [ :percent, "12.5" ])
    # A tax-exempt client: no rates. A discount bigger than the work.
    both(lines: [ { q: "1", p: 4_500 }, { q: "4", p: 1_250 } ], discount: [ :amount, 99_999 ])
    # Prices that include tax, mixed rates, rounding at each step.
    both(lines: [ { q: "1", p: 10_625, r: [ STATE ] }, { q: "3", p: 1_001, r: [ STATE, COUNTY ] }, { q: "7", p: 333, r: [ ODD ] } ], incl: true, discount: [ :percent, "5" ])
    # An invoice: its line shares of the quote's discount (PAY-08), the quote discount by rates,
    # progress billed earlier coming off a finishing invoice (credits with the tax they carried),
    # and the tax on earlier invoices (07-payments D6).
    both(lines: [ { q: "1", p: 50_000, r: [ STATE ], share: 2_500 }, { q: "2", p: 7_500, r: [ STATE, COUNTY ] },
                  { q: "1", p: -12_000, r: [ STATE ], credit: true, fixed: { STATE => 750 } } ],
         share: [ [ [ STATE ], 1_500 ], [ [ STATE, COUNTY ], 600 ] ], prior: { STATE => [ 20_000, 1_250 ], COUNTY => [ 5_000, 50 ] })
    both(lines: [ { q: "1", p: 21_250, r: [ STATE ] }, { q: "1", p: -5_313, r: [ STATE ], credit: true, fixed: { STATE => 313 } } ],
         incl: true, share: [ [ [ STATE ], 1_000 ] ])
  end

  test "totals keep up with typing before the save returns; the saved figures win; a refused save keeps the last saved" do
    visit edit_admin_quote_path(@quote)
    assert_selector "#quote_totals", text: "$90.00"
    execute_script("document.querySelector('[data-controller~=quote-builder]').dataset.quoteBuilderDelayValue = '600000'") # no save until asked
    find("#line-qty-a").fill_in(with: "3")
    find("#line-price-a").fill_in(with: "19.99")
    assert_selector "#line-total-a", text: "$59.97"
    assert_selector "#quote_totals[aria-live=off] .quote-totals-total", text: "$59.97" # quiet while typing (owner, 2026-12-21)
    assert_equal 90_00, Tenancy.with_business(@business) { @quote.reload.totals.total.cents }, "not saved yet"

    execute_script("document.querySelector('[data-controller~=quote-builder]').dataset.quoteBuilderDelayValue = '10'")
    find("#line-qty-a").fill_in(with: "4")
    assert_selector "#quote_totals[aria-live=polite] .quote-totals-total", text: "$79.96" # the saved figures are heard
    assert_selector "#save_status", text: "Saved", visible: :all
    assert_equal 79_96, Tenancy.with_business(@business) { @quote.reload.totals.total.cents }

    find("#line-qty-a").fill_in(with: "-1") # refused (#493): the totals stay as last saved
    assert_selector "#save_status", text: /Not saved/, visible: :all
    assert_selector "#quote_totals .quote-totals-total", text: "$79.96"
  end

  test "Send is under the total, and in a bar at the bottom on a phone" do
    visit edit_admin_quote_path(@quote)
    assert_no_selector ".page-head a", text: "Send quote"
    assert_selector "#builder-send a.btn-primary", text: "Send quote"
    assert_text "Send it from under the total when it’s ready."
    assert_no_selector "#builder-bar", visible: true

    page.current_window.resize_to(360, 700)
    within("#builder-bar") do
      assert_text "$90.00"
      assert_link "Send quote"
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  # Owner, 2026-12-21: nothing to send yet, so Send is off and says why; a saved line turns it on.
  test "an empty quote's Send is off until a line is saved" do
    empty = Tenancy.with_business(@business) { Quote.start(client: @quote.client).tap(&:save!) }
    visit edit_admin_quote_path(empty)
    assert_selector "#builder-send button[disabled][aria-describedby=builder-send-why]", text: "Send quote"
    assert_selector "#builder-send-why", text: "Add a line to send it."
    click_on "Add a line"
    find("[data-field=name]", match: :first).fill_in(with: "Mowing")
    find("[data-field=unit_price]:not([type=hidden])", match: :first).fill_in(with: "45")
    assert_selector "#builder-send a.btn-primary", text: "Send quote"
    assert_no_selector "#builder-send-why"
  end
end
