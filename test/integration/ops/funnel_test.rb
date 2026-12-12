require "test_helper"

# #614: the operator console's funnel: businesses created in a period, how many went on to serve
# a first client, record a payment and subscribe, their first steps and trial outcomes, as counts
# and percentages from the database. Operators only.
class Ops::FunnelTest < ActionDispatch::IntegrationTest
  def cell(table, row, column) = css_select("##{table}-#{row} td")[column].text

  setup do
    Business.update_all(created_at: 1.year.ago - 1.day) # the fixtures fall outside every period
  end

  test "non-operators get not found" do
    get ops_funnel_path
    assert_response :not_found
    sign_in users(:two)
    get ops_funnel_path
    assert_response :not_found
  end

  test "counts and percentages for the period's sign-ups, with their first steps and trial outcomes" do
    one, two = businesses(:one), businesses(:two)
    one.update_columns(created_at: 3.days.ago, first_quote_sent_at: 2.days.ago, first_quote_approved_at: 1.day.ago, first_client_served_at: 1.day.ago,
                       first_payment_recorded_at: 1.hour.ago, subscribed_at: 1.hour.ago, trial_plan_id: plans(:business).id, trial_ends_at: 5.days.from_now,
                       billing_status: "active")
    two.update_columns(created_at: 10.days.ago, first_visit_scheduled_at: 9.days.ago, first_client_served_at: 9.days.ago,
                       trial_plan_id: plans(:business).id, trial_ends_at: 1.day.ago, billing_status: "free")

    sign_in_operator
    get ops_funnel_path
    assert_response :success
    assert_select "nav a[aria-current=page]", "Funnel"
    assert_select "#funnel-summary", /2 businesses created/
    assert_equal [ "2", "100%" ], [ cell("funnel-steps", "created", 1), cell("funnel-steps", "created", 2) ]
    assert_equal [ "2", "100%" ], [ cell("funnel-steps", "first-client-served", 1), cell("funnel-steps", "first-client-served", 2) ]
    assert_equal [ "1", "50%" ], [ cell("funnel-steps", "first-payment-recorded", 1), cell("funnel-steps", "first-payment-recorded", 2) ]
    assert_equal [ "1", "50%" ], [ cell("funnel-steps", "subscribed", 1), cell("funnel-steps", "subscribed", 2) ]
    assert_equal "1", cell("funnel-first-steps", "first-quote-sent", 1)
    assert_equal "1", cell("funnel-first-steps", "first-visit-scheduled", 1)
    assert_equal "0", cell("funnel-first-steps", "first-invoice-sent", 1)
    assert_equal [ "1", "50%" ], [ cell("funnel-trials", "paid", 1), cell("funnel-trials", "paid", 2) ]
    assert_select "#funnel-steps-subscribed td", text: "Paid"
    assert_equal [ "1", "50%" ], [ cell("funnel-trials", "free", 1), cell("funnel-trials", "free", 2) ]
    assert_equal "0", cell("funnel-trials", "trialing", 1)

    get ops_funnel_path(days: 7)
    assert_select "#funnel-summary", /1 business created/
    assert_equal "100%", cell("funnel-steps", "subscribed", 2)

    get ops_funnel_path(days: "30", from: 12.days.ago.to_date.iso8601, to: 8.days.ago.to_date.iso8601) # typed dates win
    assert_select "#funnel-summary", /1 business created/
    assert_equal "0", cell("funnel-steps", "subscribed", 1)
    assert_equal "1", cell("funnel-trials", "free", 1)
    assert_select "#from[value=?]", 12.days.ago.to_date.iso8601

    assert_select "#days option[selected]", false

    get ops_funnel_path(days: "", from: 2.days.from_now.to_date.iso8601)
    assert_select "#funnel-summary", /0 businesses created/
    assert_equal "–", cell("funnel-steps", "created", 2)

    get ops_funnel_path(days: "", from: "+300000-01-01")
    assert_response :success, "a far-off year is ignored, not an error"
    assert_select "#funnel-summary", /2 businesses created, .* to /, "the last 30 days instead"
  end

  test "activation and paid split by each business's workflow (#618)" do
    one, two = businesses(:one), businesses(:two)
    one.update_columns(created_at: 3.days.ago, first_client_served_at: 1.day.ago, subscribed_at: 1.hour.ago)
    two.update_columns(created_at: 4.days.ago, requests_enabled: false, quotes_enabled: false)
    sign_in_operator
    get ops_funnel_path
    assert_equal [ "Requests and quotes", "1", "1 (100%)", "1 (100%)" ], (0..3).map { cell("funnel-workflows", "full", _1).squish }
    assert_equal [ "1", "0 (0%)", "0 (0%)" ], (1..3).map { cell("funnel-workflows", "jobs-only", _1).squish }
    assert_equal [ "0", "0 (–)" ], (1..2).map { cell("funnel-workflows", "no-quotes", _1).squish }
    assert_select "#funnel-workflows tbody tr", 4
  end

  test "a trial with a card added but not yet charged isn't counted as paid" do
    business = businesses(:one)
    business.update_columns(created_at: 2.days.ago, trial_plan_id: plans(:business).id, trial_ends_at: 5.days.from_now, billing_status: "active")
    as_business(business) { Subscription.create!(stripe_subscription_id: "sub_trial", status: "trialing", plan: plans(:starter), interval: "monthly") }
    sign_in_operator
    get ops_funnel_path
    assert_equal [ "1", "0", "0" ], %w[card-added paid trialing].map { cell("funnel-trials", _1, 1) }
    assert_equal "0", cell("funnel-steps", "subscribed", 1)
  end
end
