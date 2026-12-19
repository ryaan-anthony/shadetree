require "application_system_test_case"

# PLT-23 (#437): a builder line's discount value shows "125.00" whole at 1280 (with the menu open)
# and on a phone; when the line is narrow, Taxed goes under the discount instead of squeezing it.
# Its description is a real two-line box.
class QuoteLineFieldsTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      Quote.start(client:).tap do |quote|
        quote.sync_line_items([ { "key" => "k1", "name" => "Spraying", "quantity" => "1", "unit_price" => "800",
                                  "discount_kind" => "amount", "discount_value" => "125.00" } ])
        quote.save!
      end
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
  end

  # Shows whole: nothing scrolled out of sight, and its text measured fits inside the box.
  def assert_fits(field, what)
    assert_operator field.evaluate_script("this.scrollWidth"), :<=, field.evaluate_script("this.clientWidth"), "#{what} is cut off"
    text_width = field.evaluate_script(<<~JS)
      (() => { const c = document.createElement("canvas").getContext("2d"), s = getComputedStyle(this);
        c.font = `${s.fontWeight} ${s.fontSize} ${s.fontFamily}`;
        return c.measureText(this.value).width + parseFloat(s.paddingLeft) + parseFloat(s.paddingRight) + parseFloat(s.borderLeftWidth) + parseFloat(s.borderRightWidth) })()
    JS
    assert_operator text_width, :<=, field.evaluate_script("this.offsetWidth"), "#{what} doesn't fit its box"
  end

  test "the discount value and the description show whole at 1280 and 390" do
    [ [ 1280, 900 ], [ 390, 844 ] ].each do |width, height|
      page.current_window.resize_to(width, height)
      visit edit_admin_quote_path(@quote)
      value = find_field("Discount value", with: "125.00")
      assert_fits value, "At #{width} px \"125.00\""
      find("summary", text: "Add a description").click
      assert_operator find_field("Description").evaluate_script("this.getBoundingClientRect().height"), :>=, 56, "At #{width} px the description box is one line"
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  # PLT-25: money boxes show the currency, as Record a payment does; a discount shows it for an
  # amount and "%" for a percentage, changing with the kind chosen.
  test "the price and discount boxes show $ or %, at 1280 and 360" do
    [ [ 1280, 900 ], [ 360, 800 ] ].each do |width, height|
      page.current_window.resize_to(width, height)
      visit edit_admin_quote_path(@quote)
      within("#line-k1") do
        assert_selector ".input-group:has(#line-price-k1) .input-addon", text: "$"
        assert_selector ".input-group:has(#line-discount-k1) .input-addon", text: "$"
        assert_no_selector ".input-group:has(#line-discount-k1) .input-addon", text: "%"
        select "%", from: "Discount"
        assert_selector ".input-group:has(#line-discount-k1) .input-addon", text: "%"
        assert_no_selector ".input-group:has(#line-discount-k1) .input-addon", text: "$"
        select "None", from: "Discount"
        assert_no_selector ".input-group:has(#line-discount-k1) .input-addon"
        select "Amount", from: "Discount"
      end
      within(".discount-entry:has(#quote_discount_value)") do
        assert_no_selector ".input-addon"
        select "Amount", from: "Quote discount"
        assert_selector ".input-addon", text: "$"
        select "None", from: "Quote discount"
      end
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end

  # PLT-25: "CA$" and "A$" are wider than "$"; the price and discount still fit, at 1280 the
  # discount's kind and value share a row (owner, 2026-12-19), and at 1024 the line stays inside its
  # card.
  test "in every currency the price and discount fit their boxes, at 1280 and 1024" do
    Money::CURRENCIES.each_value do |currency|
      as_business(@business) do
        @quote.update_columns(currency: currency.code)
        @quote.line_items.sole.update!(unit_price: "12500")
      end
      [ [ 1280, 900 ], [ 1024, 768 ] ].each do |width, height|
        page.current_window.resize_to(width, height)
        visit edit_admin_quote_path(@quote)
        assert_selector ".input-group:has(#line-price-k1) .input-addon", text: currency.symbol, exact_text: true
        assert_fits find_field("line-price-k1", with: "12500.00"), "At #{width} px #{currency.code}'s price"
        assert_fits find_field("Discount value", with: "125.00"), "At #{width} px #{currency.code}'s discount"
        assert_operator page.evaluate_script("document.querySelector('#line-k1 .discount-entry').getBoundingClientRect().right"), :<=,
                        page.evaluate_script("document.querySelector('#line-k1').getBoundingClientRect().right") + 0.5, "At #{width} px #{currency.code}'s discount leaves the line"
        next unless width == 1280

        tops = %w[#line-discount-kind-k1 #line-discount-k1].map { page.evaluate_script("Math.round(document.querySelector('#{_1}').getBoundingClientRect().top)") }
        assert_equal 1, tops.uniq.size, "At 1280 px #{currency.code}'s discount kind and value aren't on one row"
      end
    end
  ensure
    page.current_window.resize_to(1400, 1400)
  end
end
