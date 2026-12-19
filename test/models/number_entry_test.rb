require "test_helper"

# #587: numbers typed for money and quantities: a decimal comma, too small, rounded, too large.
class NumberEntryTest < ActiveSupport::TestCase
  setup { @business = businesses(:one) }

  test "Money.parse refuses a decimal comma and still reads thousands" do
    [ "12,50", "12,5", " $7,05 ", "1.250,50" ].each do |typed|
      error = assert_raises(Money::DecimalComma, typed) { Money.parse(typed, "USD") }
      assert_equal "Use a dot for cents, like 12.50", error.message
      assert_kind_of ArgumentError, error
    end
    assert_equal [ 125_000, 125_000, 125_050 ], [ "1,250", "1,250.00", "$1,250.50" ].map { Money.parse(_1, "USD").cents }
  end

  def line(**attributes) = as_business(@business) { QuoteLineItem.new(quote: Quote.new(currency: "USD"), key: "k", name: "Mowing", **attributes) }

  test "a money field says how to type a decimal comma, and a huge amount is too large, not a 500" do
    priced = line(quantity: "1", unit_price: "12,50")
    assert_not priced.valid?
    assert_includes priced.errors.full_messages, "Unit price has a decimal comma. Use a dot for cents, like 12.50"
    assert_equal "12,50", priced.unit_price_before_type_cast

    huge = line(quantity: "1", discount_kind: "amount", discount_amount: "1e20")
    assert_not huge.valid?
    assert_includes huge.errors[:discount_amount], "is too large"
  end

  test "a quantity that would be stored as 0 is refused; one rounded to fit says so" do
    tiny = line(quantity: "0.00001")
    assert_not tiny.valid?
    assert_equal [ "is too small: use at least 0.0001" ], tiny.errors[:quantity]

    rounded = line(quantity: "0.666667")
    assert rounded.valid?
    assert rounded.quantity_rounded?
    assert_not line(quantity: "0.5").tap(&:valid?).quantity_rounded?
  end

  test "a builder line past $1,000,000 or 100,000 asks first, for those values only" do
    big = line(quantity: "1", unit_price: "2000000")
    assert big.valid?, "copies (no confirm box) aren't asked"

    big.check_large_values("")
    assert_not big.valid?
    assert big.large_values_unconfirmed?
    assert_equal [ "Is $2,000,000.00 right? Check “Yes, that's right” under the line to save it." ], big.errors[:base]

    big.check_large_values(big.large_values_key)
    assert big.valid?

    many = line(quantity: "150000", unit_price: "2000000")
    many.check_large_values(big.large_values_key)
    assert_not many.valid?, "ticked for other values"
    assert_match "Is $2,000,000.00 × 150,000 right?", many.errors[:base].first

    fine = line(quantity: "100000", unit_price: "1000000")
    fine.check_large_values("")
    assert fine.valid?, "at the limits isn't over them"
  end

  test "a catalog price over $1,000,000 asks from the form" do
    as_business(@business) do
      item = CatalogItem.new(name: "Estate", unit_price: "1500000", confirm_large: "")
      assert_not item.valid?
      assert_match "Is $1,500,000.00 right?", item.errors[:unit_price].first
      item.confirm_large = item.unit_price_cents.to_s
      assert item.save
      assert CatalogItem.new(name: "Imported", unit_price: "1500000").valid?, "only the form asks"
    end
  end
end
