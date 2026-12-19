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

  test "the discount value and the description show whole at 1280 and 390" do
    [ [ 1280, 900 ], [ 390, 844 ] ].each do |width, height|
      page.current_window.resize_to(width, height)
      visit edit_admin_quote_path(@quote)
      value = find_field("Discount value", with: "125.00")
      assert_operator value.evaluate_script("this.scrollWidth"), :<=, value.evaluate_script("this.clientWidth"), "At #{width} px the discount value is cut off"
      text_width = value.evaluate_script(<<~JS)
        (() => { const c = document.createElement("canvas").getContext("2d"), s = getComputedStyle(this);
          c.font = `${s.fontWeight} ${s.fontSize} ${s.fontFamily}`;
          return c.measureText(this.value).width + parseFloat(s.paddingLeft) + parseFloat(s.paddingRight) + parseFloat(s.borderLeftWidth) + parseFloat(s.borderRightWidth) })()
      JS
      assert_operator text_width, :<=, value.evaluate_script("this.offsetWidth"), "At #{width} px \"125.00\" doesn't fit its box"
      find("summary", text: "Description").click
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
end
