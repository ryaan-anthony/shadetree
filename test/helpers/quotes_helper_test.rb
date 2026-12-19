require "test_helper"

# PLT-25: the builders' money boxes show the document's currency, and a discount "%" as well.
class QuotesHelperTest < ActionView::TestCase
  test "money_box puts the currency before the box, and for a discount % after it" do
    render inline: <<~ERB
      <%= money_box("EUR") { tag.input(id: "price", class: "input") } %>
      <%= money_box("USD", discount: true, extra: "flex-1") { tag.input(id: "discount", class: "input") } %>
    ERB
    assert_select ".input-group > .input-addon:first-child[aria-hidden=true] + #price", 1
    assert_select ".input-group:has(#price) .input-addon", text: "€", count: 1
    assert_select ".input-group.flex-1 > .input-addon.discount-amount", "$"
    assert_select ".input-group.flex-1 > #discount + .input-addon.discount-percent", "%"
  end
end
