require "test_helper"

class Billing::PlanSyncTest < ActiveSupport::TestCase
  test "creates a product per paid plan, monthly and yearly prices by lookup key, and the portal settings" do
    log = Billing::PlanSync.new.run!

    paid = Plan.listed.reject(&:free?) # #615: a hidden plan without a product isn't created
    assert_equal paid.map(&:stripe_product_id).sort, stripe.products.keys.sort
    assert_nil stripe.products["shadetree_free"]
    monthly = stripe.prices.find { _1[:lookup_key] == "shadetree_pro_monthly" }
    assert_equal [ 4900, "usd", { interval: "month" }, "shadetree_pro", "exclusive" ],
                 monthly.values_at(:unit_amount, :currency, :recurring, :product, :tax_behavior)
    assert_equal 49000, stripe.prices.find { _1[:lookup_key] == "shadetree_pro_yearly" }[:unit_amount]
    assert_includes log, "pro: product created"

    config = stripe.portal_configurations.sole
    assert_equal "shadetree_default", config.metadata["shadetree"]
    switchable = config.features.subscription_update.products.map(&:product)
    assert_equal Plan.listed.reject(&:free?).map(&:stripe_product_id), switchable
    assert_equal "at_period_end", config.features.subscription_cancel.mode
    # #622: a downgrade waits for the end of the paid period; an upgrade doesn't.
    assert_equal [ "decreasing_item_amount" ], config.features.subscription_update.schedule_at_period_end.conditions.map(&:type)
    assert_equal config.id, Billing::PlanSync.portal_configuration_id
  end

  test "running again changes nothing" do
    Billing::PlanSync.new.run!
    before = stripe.prices.size

    log = Billing::PlanSync.new.run!

    assert_equal before, stripe.prices.size
    assert_equal [ "customer portal: settings updated" ], log
    assert_equal 1, stripe.portal_configurations.size
  end

  test "a changed price gets a new price that takes the lookup key; the old one is archived" do
    Billing::PlanSync.new.run!
    old = stripe.prices.find { _1[:lookup_key] == "shadetree_pro_monthly" }
    plans(:pro).update!(monthly_price_cents: 2400)

    log = Billing::PlanSync.new.run!

    current = stripe.prices.select { _1[:lookup_key] == "shadetree_pro_monthly" }.sole
    assert_equal 2400, current[:unit_amount]
    assert_not old[:active]
    assert_includes log, "shadetree_pro_monthly: new price (the old one is archived)"
    assert_equal current[:id], Billing.price_id(plans(:pro), "monthly")
  end

  test "a price made without a tax behavior is replaced by one before tax" do
    Billing::PlanSync.new.run!
    old = stripe.prices.find { _1[:lookup_key] == "shadetree_pro_monthly" }
    old[:tax_behavior] = "unspecified"

    Billing::PlanSync.new.run!

    assert_not old[:active]
    assert_equal "exclusive", stripe.prices.find { _1[:lookup_key] == "shadetree_pro_monthly" }[:tax_behavior]
  end

  test "a plan made free has its product archived, and a dropped yearly price is archived" do
    Billing::PlanSync.new.run!
    plans(:pro).update!(annual_price_cents: 0)
    plans(:business).update!(monthly_price_cents: 0, annual_price_cents: 0, default: false)

    log = Billing::PlanSync.new.run!

    assert_empty stripe.prices.select { _1[:lookup_key] == "shadetree_pro_yearly" }
    assert_includes log, "shadetree_pro_yearly: archived (no yearly price)"
    assert_not stripe.products["shadetree_business"][:active]
  end

  test "lookup keys name the plan and interval" do
    assert_equal "shadetree_pro_yearly", plans(:pro).lookup_key("yearly")
    assert_equal [ plans(:pro), "yearly" ], Plan.for_lookup_key("shadetree_pro_yearly")
    assert_nil Plan.for_lookup_key("shadetree_nope_monthly")
    assert_nil Plan.for_lookup_key("other_pro_monthly")
    assert_raises(KeyError) { plans(:pro).lookup_key("weekly") }
  end
end
