require "test_helper"

# #614: the funnel's milestones are set once per business, by the code that reaches them, and
# each sends its analytics event once, after commit, with no ids or personal data.
class FunnelTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one)
    @owner = users(:one)
    @client = as_business(@business) { Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ]) }
  end

  def with_analytics
    env = { "ANALYTICS_HOST" => "https://stats.example.com", "ANALYTICS_DOMAIN" => "getshadetree.com", "APP_ENVIRONMENT" => "production" }
    env.each { ENV[_1] = _2 }
    Rails.configuration.x.analytics = true
    yield
  ensure
    env.each_key { ENV.delete(_1) }
    Rails.configuration.x.analytics = false
  end

  def events = enqueued_jobs.select { _1["job_class"] == "AnalyticsEventJob" }.map { |job| job["arguments"].then { [ _1[0], _1[4]&.except("_aj_ruby2_keywords", "_aj_symbol_keys") ].compact } }

  def sent_quote
    as_business(@business) do
      Quote.start(client: @client).tap do
        _1.sync_line_items([ { "key" => "a", "name" => "Mowing", "quantity" => "1", "unit_price" => "40" } ])
        _1.save!
        _1.mark_sent!(by: @owner, channel: "link")
      end
    end
  end

  def invoice
    as_business(@business) do
      Invoice.start(client: @client).tap do
        _1.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ])
        _1.save!
      end
    end
  end

  test "the first approved quote sets the approval and activation once, and sends both events once" do
    quote = sent_quote
    second = sent_quote
    with_analytics do
      as_business(@business) { quote.record_response!(:approve, by: @owner, signer_name: "Maria Lopez", message: "Phone") }
      @business.reload
      assert @business.first_quote_approved_at
      assert_equal @business.first_quote_approved_at, @business.first_client_served_at
      assert_equal [ [ "First Quote Approved" ], [ "First Client Served", { "via" => "quote_approved", "workflow" => "full" } ] ], events

      approved = @business.first_quote_approved_at
      travel 1.hour do
        as_business(@business) { second.record_response!(:approve, by: @owner, signer_name: "Maria Lopez", message: "Phone") }
      end
      assert_equal approved, @business.reload.first_quote_approved_at, "set once"
      assert_equal 2, events.size, "no second event"
    end
  end

  test "a scheduled visit, a sent invoice and a payment each set their own first, and the first of them is activation" do
    with_analytics do
      job = as_business(@business) { Job.create!(client: @client, title: "Spring cleanup") }
      as_business(@business) { job.visits.new(scheduled_on: @business.today + 1, timing: "anytime", duration_minutes: 60).schedule!(by: @owner) }
      @business.reload
      assert @business.first_visit_scheduled_at
      assert_equal @business.first_visit_scheduled_at, @business.first_client_served_at
      assert_equal [ [ "First Job Scheduled" ], [ "First Client Served", { "via" => "visit_scheduled", "workflow" => "full" } ] ], events

      served = @business.first_client_served_at
      bill = invoice
      travel 1.minute do
        as_business(@business) { bill.mark_sent!(by: @owner, channel: "link") }
      end
      @business.reload
      assert @business.first_invoice_sent_at
      assert_equal served, @business.first_client_served_at, "activation keeps the first"
      assert_equal 2, events.size, "an invoice sent has no event of its own"

      as_business(@business) { bill.record_payment!(by: @owner, amount: "100", payment_method: "cash", received_on: @business.today) }
      assert @business.reload.first_payment_recorded_at
      assert_equal [ "First Payment Recorded" ], events.last
    end
  end

  test "a test client's work sets no milestone and sends Test Sent instead; the backfill skips it too (#618)" do
    tester = as_business(@business) { TestClient.for(@owner) }
    with_analytics do
      quote = as_business(@business) do
        Quote.start(client: tester).tap { _1.sync_line_items([ { "key" => "a", "name" => "Mowing", "quantity" => "1", "unit_price" => "40" } ]) }.tap(&:save!)
      end
      as_business(@business) do
        quote.mark_sent!(by: @owner, channel: "email", recipient: @owner.email)
        quote.record_response!(:approve, by: @owner, signer_name: "Me", message: "Phone")
        bill = Invoice.start(client: tester).tap { _1.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "10" } ]) }.tap(&:save!)
        bill.mark_sent!(by: @owner, channel: "link")
        bill.record_payment!(by: @owner, amount: "10", payment_method: "cash", received_on: @business.today)
      end
      @business.reload
      assert_equal [ nil ] * 5, [ @business.first_quote_sent_at, @business.first_quote_approved_at, @business.first_invoice_sent_at,
                                  @business.first_payment_recorded_at, @business.first_client_served_at ]
      assert_equal [ [ "Test Sent", { "kind" => "quote" } ], [ "Test Sent", { "kind" => "invoice" } ] ], events
    end
    Funnel.backfill!
    assert_nil @business.reload.first_client_served_at, "the backfill ignores test clients"
  end

  test "First Client Served carries the workflow the business had then (#618)" do
    @business.update!(requests_enabled: false, quotes_enabled: false)
    with_analytics do
      bill = invoice
      as_business(@business) { bill.mark_sent!(by: @owner, channel: "link") }
      assert_equal [ [ "First Client Served", { "via" => "invoice_sent", "workflow" => "jobs_only" } ] ], events
    end
    assert_equal({ [ true, true ] => "full", [ false, true ] => "no_requests", [ true, false ] => "no_quotes", [ false, false ] => "jobs_only" },
                 [ true, false ].product([ true, false ]).to_h { |requests, quotes| [ [ requests, quotes ], Business.workflow_key(requests:, quotes:) ] })
    assert_equal Business::WORKFLOWS.keys, Analytics::PROPS.fetch("workflow")
  end

  test "a payment recorded on a draft invoice marks it sent too, so the client counts as served" do
    as_business(@business) { invoice.record_payment!(by: @owner, amount: "100", payment_method: "cash", received_on: @business.today) }
    @business.reload
    assert_equal [ true, true, true ], [ @business.first_invoice_sent_at, @business.first_payment_recorded_at, @business.first_client_served_at ].map(&:present?)
  end

  test "a change that's rolled back sets nothing and sends nothing" do
    with_analytics do
      Business.transaction do
        Funnel.reached!(@business, :payment_recorded)
        raise ActiveRecord::Rollback
      end
      assert_nil @business.reload.first_payment_recorded_at
      assert_empty events
    end
  end

  test "the first paid subscription is sent with its plan, cycle and when it came against the trial; later ones aren't" do
    with_analytics do
      @business.update_columns(billing_status: "trialing", trial_plan_id: plans(:business).id, trial_ends_at: 3.days.from_now)
      assert Funnel.paid!(@business, plan: plans(:starter), interval: "monthly")
      assert_not Funnel.paid!(@business, plan: plans(:business), interval: "yearly")
      assert_equal [ [ "Plan Subscribed", { "plan" => "starter", "cycle" => "monthly", "trial" => "during" } ] ], events
      assert @business.reload.subscribed_at
    end
    @business.update_columns(billing_status: "active", trial_ends_at: 2.hours.ago)
    assert_equal "during", Funnel.trial_phase(@business, Time.current), "Stripe's charge as the trial ends"
    @business.update_columns(billing_status: "free", trial_ends_at: 3.days.ago)
    assert_equal "after", Funnel.trial_phase(@business, Time.current)
    @business.update_columns(trial_ends_at: 30.days.ago)
    assert_equal "none", Funnel.trial_phase(@business, Time.current)
    @business.update_columns(trial_plan_id: nil, trial_ends_at: nil)
    assert_equal "none", Funnel.trial_phase(@business, Time.current)
  end

  test "a card added during the trial isn't paid until Stripe's first charge makes it active" do
    @business.update_columns(trial_plan_id: plans(:business).id, trial_ends_at: 5.days.from_now)
    customer = with_stripe_customer(@business)
    id = stripe.add_subscription(customer:, plan: plans(:starter), status: "trialing")
    with_analytics do
      Billing::SubscriptionSync.refresh!(@business, id)
      assert_nil @business.reload.subscribed_at
      assert_empty events.select { _1.first == "Plan Subscribed" }

      travel 5.days + 1.hour do
        stripe.subscriptions[id][:status] = "active"
        Billing::SubscriptionSync.refresh!(@business, id)
      end
      assert @business.reload.subscribed_at
      assert_equal [ "Plan Subscribed", { "plan" => "starter", "cycle" => "monthly", "trial" => "during" } ], events.last
    end
  end

  test "Stripe's active subscription sets subscribed_at; the end of a trial sends Moved to Free with the reason" do
    customer = with_stripe_customer(@business)
    with_analytics do
      Billing::SubscriptionSync.refresh!(@business, stripe.add_subscription(customer:, plan: plans(:starter)))
      assert @business.reload.subscribed_at
      assert_equal [ "Plan Subscribed", { "plan" => "starter", "cycle" => "monthly", "trial" => "none" } ], events.last
    end

    business = businesses(:two)
    business.update_columns(trial_plan_id: plans(:business).id, trial_ends_at: 1.day.from_now)
    business.with_lock { Billing::PlanResolver.apply!(business) }
    with_analytics do
      travel 2.days do
        business.with_lock { Billing::PlanResolver.apply!(business) }
      end
      assert_equal [ "Moved to Free", { "reason" => "trial_ended" } ], events.last
      assert_nil business.reload.subscribed_at
    end
  end

  test "the backfill fills empty milestones from the records, once, and sends nothing" do
    quote = sent_quote
    as_business(@business) { quote.record_response!(:approve, by: @owner, signer_name: "Maria Lopez", message: "Phone") }
    as_business(@business) { invoice.mark_sent!(by: @owner, channel: "link") }
    @business.update_columns(first_quote_approved_at: nil, first_invoice_sent_at: nil, first_client_served_at: nil)
    with_analytics do
      filled = Funnel.backfill!
      assert_equal 1, filled[:first_quote_approved_at]
      assert_equal 1, filled[:first_client_served_at]
      assert_empty events
    end
    @business.reload
    assert_equal @business.first_quote_approved_at, @business.first_client_served_at
    assert @business.first_invoice_sent_at
    assert_equal 0, Funnel.backfill!.values.sum, "a second run changes nothing"
  end

  test "the backfill moves a milestone set after the deploy back to when the records show it first happened" do
    quote = sent_quote
    travel_to 2.months.ago do
      as_business(@business) { quote.record_response!(:approve, by: @owner, signer_name: "Maria Lopez", message: "Phone") }
    end
    approved = @business.reload.first_quote_approved_at
    @business.update_columns(first_quote_approved_at: 1.hour.ago, first_client_served_at: 1.hour.ago, first_visit_scheduled_at: 1.hour.ago)
    filled = Funnel.backfill!
    @business.reload
    assert_equal [ 1, 1 ], filled.values_at(:first_quote_approved_at, :first_client_served_at)
    assert_in_delta approved, @business.first_quote_approved_at, 1
    assert_in_delta approved, @business.first_client_served_at, 1, "activation follows the earlier approval"
    assert_in_delta 1.hour.ago, @business.first_visit_scheduled_at, 5, "no record shows an earlier visit: kept"
  end

  test "a subscription's first charge backfills when it was paid" do
    Tenancy.with_business(@business) { BillingEvent.record!("payment_succeeded", details: { "amount_cents" => 1900 }, at: 3.days.ago) }
    Funnel.backfill!
    assert_in_delta 3.days.ago, @business.reload.subscribed_at, 5
  end

  test "analytics refuses properties and values outside its lists, before anything is saved" do
    assert_raises(ArgumentError) { Analytics.track("Moved to Free", props: { email: "a@example.com" }) }
    assert_raises(ArgumentError) { Analytics.track("Moved to Free", props: { reason: "Maria Lopez asked" }) }
    assert_raises(ArgumentError) { Analytics.track("Plan Subscribed", props: { plan: "Maria's plan" }) }
    assert_equal({ "plan" => "starter", "trial" => "after" }, Analytics.checked_props("Plan Subscribed", plan: "starter", trial: "after"))
    assert_equal Billing::LAPSES.keys + [ "other" ], Analytics::PROPS.fetch("reason"), "every reason PlanResolver can give"
    assert_equal Plan::INTERVALS.keys, Analytics::PROPS.fetch("cycle")
    assert_raises(KeyError) do
      Business.transaction { Funnel.track_after_commit("Not An Event") }
    end
  end
end
