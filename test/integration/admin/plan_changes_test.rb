require "test_helper"

# #622: choosing a lower plan on Settings → Plan opens one summary of what's over its limits, with
# the owner's choices, before going on to Stripe. Upgrades go straight to Stripe.
class Admin::PlanChangesTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 12, 9, 15)
    @business = businesses(:one)
    @business.update!(plan_overrides: {})
    Billing::PlanSync.new.run!
    @owner = users(:one)
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def subscribe(plan)
    customer = with_stripe_customer(@business)
    id = stripe.add_subscription(customer:, plan:, interval: "monthly")
    Billing::SubscriptionSync.refresh!(@business, id)
    @business.reload
  end

  def join(name, at:)
    user = User.create!(email: "#{name.downcase}-#{SecureRandom.hex(3)}@example.com", password: "password123", first_name: name, last_name: "Test", confirmed_at: Time.current)
    travel_to(at) { BusinessUser.create!(user:, business: @business, role: "technician") }
    @business.business_users.find_by!(user:)
  end

  test "a lower plan's button opens the summary; a higher one goes to Stripe" do
    subscribe(plans(:pro))
    get admin_plan_path
    assert_select "#choose-free a[href=?]", new_admin_plan_change_path(plan: "free", interval: "monthly"), "Switch to Free"
    assert_select "#choose-business form[action=?]", admin_billing_checkout_path
  end

  test "the summary lists people, automations and locations over the new plan, with the defaults, and when it takes effect" do
    subscribe(plans(:business))
    people = 5.times.map { join("P#{_1}", at: (10 - _1).days.ago) }
    north = as_business(@business) { Location.create!(name: "North yard") }
    as_business(@business) { 11.times { AutomationRule.create!(name: "Rule #{_1}", trigger: "quote_sent", actions: [ { "type" => "notify_team", "team" => "office" } ]) } }

    get new_admin_plan_change_path(plan: "pro", interval: "monthly")
    assert_response :success
    assert_select "#plan-change-when", /at the end of your paid period/
    assert_select "#plan-change-people input[type=checkbox][name='keep[]']", 5
    assert_select "#keep_#{people.last.uid}:not([checked])", 1, "the most recently joined goes by default"
    assert_select "#keep_#{people.first.uid}[checked]", 1
    assert_select "#plan-change-automations", /all of them pause and are marked “Paused: over your plan's limit”/
    assert_select "#plan-change-automations li", 11
    assert_select "#location_#{@business.primary_location.uid}[checked]", 1, "the main location by default"
    assert_select "#location_#{north.uid}:not([checked])", 1
    assert_select "#plan-change-features", /Unlimited locations/
    assert_select "#plan-change-storage", 0, "storage isn't metered yet (#625)"
  end

  test "confirming saves the choices and schedules the switch for the end of the paid period; Stripe moving the subscription applies them" do
    customer = with_stripe_customer(@business)
    id = stripe.add_subscription(customer:, plan: plans(:business), interval: "monthly")
    Billing::SubscriptionSync.refresh!(@business, id)
    people = 5.times.map { join("P#{_1}", at: (10 - _1).days.ago) }
    north = as_business(@business) { Location.create!(name: "North yard") }
    keep = people.last(4).map(&:uid)
    period_end = as_business(@business) { @business.reload_subscription.current_period_end }

    post admin_plan_change_path, params: { plan: "pro", interval: "monthly", keep:, location: north.uid }

    assert_redirected_to admin_plan_path
    assert_equal "You'll move to Pro on #{period_end.in_time_zone(@business.time_zone).to_date.to_fs(:long)}. Until then everything keeps working.", flash[:notice]
    assert_empty stripe.portal_sessions, "scheduled here, not in the portal"
    schedule = stripe.schedules.values.sole
    assert_equal [ stripe.prices.find { _1[:lookup_key] == "shadetree_pro_monthly" }[:id], "none" ],
                 [ schedule[:phases].last[:items].first[:price], schedule[:proration_behavior] ]
    assert_equal({ "plan" => "pro", "members" => keep, "location" => north.uid }, @business.reload.downgrade_choices.except("chosen_at"))
    assert_equal plans(:business), @business.plan, "nothing changes until the period ends"

    get admin_plan_path
    assert_select "#scheduled-change", /Business until .*, then Pro/
    get admin_billing_path
    assert_select "#scheduled-change", /Moving to Pro on/
    assert_select "#scheduled-change-actions a[href=?]", new_admin_plan_change_path(plan: "pro", interval: "monthly"), "Change who stays"
    travel 20.minutes
    get admin_plan_path
    assert @business.reload.downgrade_choices.present?, "a scheduled change keeps its choices"

    # The end of the paid period: Stripe moves the subscription to Pro.
    travel_to period_end + 1.minute
    stripe.run_schedule!(schedule[:id])
    Billing::SubscriptionSync.refresh!(@business, id)
    assert_equal plans(:pro), @business.reload.plan
    assert_equal [ false, true, true, true, true ], people.map { _1.reload.active? }
    as_business(@business) { assert_equal [ north ], Location.active.to_a }
    assert_equal({}, @business.reload.downgrade_choices)
  end

  test "keeping the current plan undoes the scheduled switch and forgets the choices" do
    subscribe(plans(:business))
    post admin_plan_change_path, params: { plan: "pro", interval: "monthly" }
    delete admin_plan_change_path
    assert_redirected_to admin_plan_path
    assert_equal "You're staying on Business.", flash[:notice]
    assert_equal "released", stripe.schedules.values.sole[:status]
    assert_nil as_business(@business) { @business.reload_subscription.scheduled_plan }
    assert_equal({}, @business.reload.downgrade_choices)
  end

  test "choices made and then abandoned (no change followed) are forgotten" do
    subscribe(plans(:pro))
    post admin_plan_change_path, params: { plan: "free", interval: "monthly" } # off to the portal, then back without cancelling
    assert @business.reload.downgrade_choices.present?
    get admin_plan_path
    assert @business.reload.downgrade_choices.present?, "Stripe may not have told us yet"
    travel 11.minutes
    get admin_plan_path
    assert_equal({}, @business.reload.downgrade_choices)
  end

  test "another business's members and locations, and archived or unknown locations, can't be chosen" do
    subscribe(plans(:business))
    north = as_business(@business) { Location.create!(name: "North yard") }
    old = as_business(@business) { Location.create!(name: "Old yard").tap(&:archive!) }
    theirs = businesses(:two).primary_location
    their_member = businesses(:two).business_users.first

    post admin_plan_change_path, params: { plan: "pro", interval: "monthly", keep: [ their_member.uid ], location: north.uid }
    assert_equal [], @business.reload.downgrade_choices["members"]

    [ old.uid, theirs.uid, "nope" ].each do |uid|
      post admin_plan_change_path, params: { plan: "pro", interval: "monthly", location: uid }
      assert_response :unprocessable_content
      assert_equal "Choose one of the locations listed to stay active.", flash[:alert]
    end
  end

  test "ticking more people than the plan has room for shows the summary again with the reason" do
    subscribe(plans(:business))
    people = 6.times.map { join("P#{_1}", at: (10 - _1).days.ago) }

    post admin_plan_change_path, params: { plan: "pro", interval: "monthly", keep: people.map(&:uid) }

    assert_response :unprocessable_content
    assert_equal "Pro includes 5 people, counting the owners. Uncheck 2 more people to choose who stays.", flash[:alert]
    assert_select "#plan-change-people input[checked]", 6, "the ticks stay as they were sent"
    assert_equal({}, @business.reload.downgrade_choices)
  end

  test "nothing over: the summary says so; a higher plan isn't summarised" do
    subscribe(plans(:pro))
    get new_admin_plan_change_path(plan: "free", interval: "monthly")
    assert_select "#plan-change-nothing-over", /Nothing you use now is over Free's limits/
    assert_select "#plan-change-features", /Automations/
    assert_select "#plan-change-confirm[value=?]", "Continue to cancel"

    get new_admin_plan_change_path(plan: "business", interval: "monthly")
    assert_redirected_to admin_plan_path
  end

  test "only Owners choose; Admins and Technicians can't open it" do
    sign_out :user
    assert_permission_matrix(owner: true, admin: false, technician: false) { get new_admin_plan_change_path(plan: "free", interval: "monthly") }
  end

  test "after the switch, paused automations say why on Settings → Automations and on the operator console" do
    subscribe(plans(:business))
    rules = as_business(@business) { 11.times.map { AutomationRule.create!(name: "Rule #{_1}", trigger: "quote_sent", actions: [ { "type" => "notify_team", "team" => "office" } ]) } }
    @business.update_columns(comp_plan_id: plans(:pro).id)
    stripe.subscriptions.each_value { _1[:status] = "canceled" }
    @business.with_lock { Billing::SubscriptionSync.refresh!(@business, stripe.subscriptions.keys.first) }
    assert_equal plans(:pro), @business.reload.plan

    get admin_automations_path
    assert_select "#automation-#{rules.first.uid}-over-limit", /Paused: over your plan's limit. Turn on up to 10 again./
    assert_select "#automation-#{rules.first.uid} .badge", "Paused"
    patch toggle_admin_automation_path(rules.first)
    assert as_business(@business) { rules.first.reload.enabled? }

    sign_in_operator
    get ops_business_path(@business.uid)
    assert_select "#paused-automations", /Rule 1/
  end
end
