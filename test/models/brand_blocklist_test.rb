require "test_helper"

# #580: business names and handles can't pass for payment, bank or platform brands.
class BrandBlocklistTest < ActiveSupport::TestCase
  test "catches brands however they're dressed up" do
    {
      "PayPal Billing" => "PayPal", "paypal-billing" => "PayPal", "Pay Pal Services" => "PayPal", "P a y p a l" => "PayPal",
      "PayPaI Billing" => "PayPal", "Paypa1 Payments" => "PayPal", "PáyPal" => "PayPal", "Ｐａｙｐａｌ" => "PayPal",
      "Раураl Billing" => "PayPal", # Cyrillic Р, а, у
      "paypalbilling" => "PayPal", "Venm0 Support" => "Venmo", "Cash App Refunds" => "Cash App", "CA$H APP" => "Cash App",
      "Zelle Transfers" => "Zelle", "Stripe Payments" => "Stripe", "Square Invoices" => "Square", "Apple Pay" => "Apple Pay",
      "Google Pay Help" => "Google Pay", "Chase Bank Billing" => "Chase", "Bank of America" => "Bank of America",
      "wellsfargo-alerts" => "Wells Fargo", "C1ti Notices" => "Citi", "Capital One" => "Capital One", "AMEX Services" => "American Express",
      "American Express" => "American Express", "Visa Billing" => "Visa", "Mastercard Team" => "Mastercard",
      "IRS Tax Notice" => "IRS", "Shadetree Support" => "Shadetree", "Shade Tree Billing" => "Shadetree"
    }.each { |name, brand| assert_equal brand, BrandBlocklist.match(name), name }
  end

  test "leaves ordinary names alone" do
    [ "Oakline Lawn & Landscape", "Gazelle Lawn Care", "Pinstripe Painting", "City Pest Control", "First Rate Movers", "Visalia Pools",
      "Big Sal's", "Squared Away Cleaning", "Chasers Carpet", "Paying It Forward Plumbing", "Stripes Lawn", "" ].each do |name|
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
