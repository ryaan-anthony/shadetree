require "test_helper"

# #580: business names and handles can't pass for payment, bank or platform brands.
class BrandBlocklistTest < ActiveSupport::TestCase
  test "catches brands however they're dressed up" do
    {
      "PayPal Billing" => "PayPal", "paypal-billing" => "PayPal", "Pay Pal Services" => "PayPal", "P a y p a l" => "PayPal",
      "PayPaI Billing" => "PayPal", "Paypa1 Payments" => "PayPal", "PáyPal" => "PayPal", "Ｐａｙｐａｌ" => "PayPal",
      "Раураl Billing" => "PayPal", # Cyrillic Р, а, у
      "PayPaІ Billing" => "PayPal", # Cyrillic І
      "PayPaǀ" => "PayPal", # U+01C0
      "paypalbilling" => "PayPal", "Venm0 Support" => "Venmo", "Cash App Refunds" => "Cash App", "CA$H APP" => "Cash App",
      "VVells Fargo" => "Wells Fargo", "wellsfargo-alerts" => "Wells Fargo", "Rnastercard" => "Mastercard", "Mastercard Team" => "Mastercard",
      "Bank of America" => "Bank of America", "Capital One" => "Capital One", "American Express" => "American Express",
      "AMEX Services" => "American Express", "Apple Pay" => "Apple Pay", "Google Pay Help" => "Google Pay",
      "Zelle Transfers" => "Zelle", "ZellePay" => "Zelle", "IRS Tax Notice" => "IRS", "IRSrefund" => "IRS",
      "Stripe Payments" => "Stripe", "StripeBilling" => "Stripe", "Square Invoices" => "Square", "Square Pay" => "Square",
      "Chase Bank Billing" => "Chase", "ChaseBank" => "Chase", "Visa Billing" => "Visa", "VisaPay" => "Visa",
      "Citibank" => "Citi", "C1ti Bank" => "Citi", "Shadetree Support" => "Shadetree", "ShadetreeBilling" => "Shadetree"
    }.each { |name, brand| assert_equal brand, BrandBlocklist.match(name), name }
  end

  test "leaves ordinary names alone, including ones that share a word with a brand" do
    [ "Oakline Lawn & Landscape", "Gazelle Lawn Care", "Pinstripe Painting", "City Pest Control", "First Rate Movers", "Visalia Pools",
      "Big Sal's", "Squared Away Cleaning", "Chasers Carpet", "Paying It Forward Plumbing", "Stripes Lawn", "Fair & Square Roofing",
      "Town Square Landscaping", "Square Deal Painting", "Chase Lawn Care", "Shade Tree Lawn", "Shade Tree Services", "Stripe & Edge Mowing", "" ].each do |name|
      assert_nil BrandBlocklist.match(name), name
    end
  end

  test "a business can't be named or handled as a brand, on sign-up or rename; existing names aren't re-checked" do
    business = Business.new(name: "PayPal Billing", owner: users(:one), country: "US")
    assert_not business.valid?
    assert_equal [ "can't include PayPal or look like it, so clients aren't misled. Choose a name of your own" ], business.errors[:name]

    existing = businesses(:one)
    assert_not existing.update(name: "Venmo Refunds")
    assert_includes existing.errors.full_messages.to_sentence, "Name can't include Venmo"
    assert_not existing.reload.update(handle: "zelle-pay")
    assert_includes existing.errors[:handle].to_sentence, "Zelle"

    existing.update_columns(name: "Stripe Lawn") # saved before the check existed
    assert existing.reload.update(phone: "555-0100"), "other edits still save"
  end
end
