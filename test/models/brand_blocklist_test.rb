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

  # #673: tech-support brands, and "support" beside any brand.
  test "catches tech-support brands" do
    {
      "Microsoft Tech Support" => "Microsoft", "Micros0ft Help" => "Microsoft", "MicrosoftSupport" => "Microsoft",
      "Google Account Team" => "Google", "Geek Squad Renewals" => "Geek Squad", "GeekSquad" => "Geek Squad", "Best Buy Services" => "Best Buy",
      "Comcast Billing" => "Comcast", "Xfinity Help" => "Xfinity", "Verizon Wireless" => "Verizon", "AT&T Support" => "AT&T", "ATT Billing" => "AT&T",
      "T-Mobile Care" => "T-Mobile", "T Mobile" => "T-Mobile", "Apple Tech Support" => "Apple", "Apple Billing" => "Apple",
      "Amazon Support" => "Amazon", "Amazon Refunds" => "Amazon", "Norton Helpdesk" => "Norton", "Norton Help Desk" => "Norton",
      "McAfee Support" => "McAfee", "McAfee Billing" => "McAfee", "Spectrum Support" => "Spectrum", "Spectrum Billing" => "Spectrum",
      "Chase Support" => "Chase", "Shade Tree Support" => "Shadetree"
    }.each { |name, brand| assert_equal brand, BrandBlocklist.match(name), name }
  end

  # #673: real trade businesses that share a word with a tech brand, and everyday trade names.
  # None of them may be refused.
  REAL_TRADE_NAMES = [
    "Apple Valley Plumbing", "Big Apple Movers", "Apple Tree Lawn Care", "Applewood Landscaping", "Crab Apple Pest Control",
    "Amazon Carpet Cleaning", "Amazon Pest Control", "Norton Plumbing & Heating", "Norton Electric", "Norton Lawn Service",
    "McAfee Heating & Air", "McAfee Roofing", "Full Spectrum Painting", "Spectrum Electric", "Spectrum Pool Service",
    "Matt's Plumbing", "Attic Pros Insulation", "Best Mobile Detailing", "Pest Mobile", "Mobile Mike's Auto Glass",
    "Verified Movers", "Best Way Movers", "Buy Rite Flooring", "Square One Painting", "Chase Lawn Care", "First Class Pest",
    "Roto-Rooter", "Mr. Rooter Plumbing", "ServiceMaster Clean", "Stanley Steemer", "Two Men and a Truck", "TruGreen",
    "Terminix", "Orkin", "Molly Maid", "Merry Maids", "Chem-Dry", "Sears Home Services", "Mosquito Joe", "Aire Serv",
    "One Hour Heating & Air", "Benjamin Franklin Plumbing", "Mister Sparky", "Window Genie", "Lawn Doctor", "Weed Man",
    "Rapid Rooter", "QuickFix Handyman", "Dale's Lawn & Snow", "Oakline Lawn & Landscape", "Help Desk Handyman",
    "Tree Support Arborists", "Support Your Local Plumber", "Shade Tree Tree Service", "Google-free Gutters", "Rainbow Restoration"
  ].freeze

  test "real trade names pass" do
    passed = REAL_TRADE_NAMES.reject { BrandBlocklist.match(_1) }
    assert_equal REAL_TRADE_NAMES - [ "Google-free Gutters" ], passed, "only the name that says Google is refused"
  end

  test "a business email can't be Shadetree's or a brand's, or pass for one" do
    {
      "support@microsoft.com" => "Microsoft", "help@support.microsoft.com" => "Microsoft", "billing@paypal.com" => "PayPal",
      "support@getshadetree.com" => "Shadetree", "Support@Staging.GetShadetree.com" => "Shadetree", "shadetree@gmail.com" => "Shadetree",
      "microsoft.support@gmail.com" => "Microsoft", "paypal.billing@outlook.com" => "PayPal", "help@micros0ft-support.net" => "Microsoft",
      "office@apple-support.co" => "Apple", "renewals@geeksquad.com" => "Geek Squad", "care@t-mobile.com" => "T-Mobile",
      "team@att.com" => "AT&T", "billing@squareup.com" => "Square"
    }.each { |address, brand| assert_equal brand, BrandBlocklist.email_match(address), address }

    [ "office@oaklinelawn.com", "dale@gmail.com", "mike@comcast.net", "bob@att.net", "jo@icloud.com", "info@googlemail.com",
      "office@applevalleyplumbing.com", "hello@nortonelectric.com", "mcafeeheating@gmail.com", "matt@verizon.net", "", nil ].each do |address|
      assert_nil BrandBlocklist.email_match(address), address
    end
  end

  test "the business and location email and phone are checked when they change" do
    business = businesses(:one)
    assert_not business.update(email: "support@microsoft.com")
    assert_equal [ "can't be Microsoft's or look like it, so clients aren't misled. Use your own email" ], business.errors[:email]
    assert_not business.reload.update(email: "support@getshadetree.com")
    assert_equal [ "can't be a Shadetree address. Use your own email" ], business.errors[:email]
    assert_not business.reload.update(phone: "12")
    assert_equal [ "needs 7 to 15 digits" ], business.errors[:phone]
    assert business.reload.update(email: "office@oaklinelawn.com", phone: "+1 (555) 010-0100")

    business.update_columns(email: "help@paypal.com", phone: "1") # saved before the check existed
    assert business.reload.update(name: "Oakline Lawn Care"), "other edits still save"

    location = Tenancy.with_business(business) { Location.new(name: "North", email: "care@xfinity.com", phone: "55") }
    location.business = business
    assert_not location.valid?
    assert_includes location.errors[:email].to_sentence, "Xfinity"
    assert_equal [ "needs 7 to 15 digits" ], location.errors[:phone]
  end
end
