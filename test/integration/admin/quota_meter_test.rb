require "test_helper"

# BIL-06: the card at the foot of the sidebar (owner, 2026-12-14, docs/mockups/app/sidebar-plan-card.html):
# on a plan with a client limit, clients served this usage period (#615), the reset date and its states
# in words; a trial's days left; on a plan with no limit, nothing unless something needs doing. Owners
# and Admins see it, the link is Upgrade or Keep for those who can buy, and it counts once per page.
class Admin::QuotaMeterTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 11, 23, 15)
    @business = businesses(:one)
    @business.update!(timezone: "America/New_York")
    @owner = users(:one)
    sign_in_as @owner
  end

  def sign_in_as(user, business: @business)
    sign_in user
    post switch_admin_business_path, params: { business: business.uid }
  end

  # `count` new clients served, each with a quote sent.
  def sent(count, business: @business)
    as_business(business) do
      count.times do
        client = Client.create!(display_name: "Client #{SecureRandom.hex(2)}", contact_methods_attributes: [ { kind: "phone", value: "5125550100" } ])
        UsageEvent.record!("quote_sent", Quote.start(client:), client:)
      end
    end
  end

  def limits(clients) = @business.update!(plan_overrides: { "limits" => { "clients_served" => clients } })

  test "on Free: the plan, a bar, \"3 of 10\" and the reset date, read as text in a region, with Upgrade" do
    get admin_root_path
    assert_select "#quota-meter .quota-label", "Free plan"
    assert_select "#quota-count", "0 of 10"
    as_business(@business) { Quote.start(client: Client.create!(display_name: "Draft only", contact_methods_attributes: [ { kind: "phone", value: "5125550101" } ])) }
    get admin_root_path
    assert_select "#quota-count", "0 of 10", "a draft doesn't count (#590, R3-61)"
    sent(3)
    get admin_quotes_path
    assert_select "section#quota-meter[aria-label='Client usage'] .quota-label:not([aria-hidden])", "Free plan"
    assert_select "#quota-count", "3 of 10"
    assert_select "#quota-meter .quota-text", text: "3 of 10 clients this month"
    assert_select "#quota-resets", "Resets Dec 1"
    assert_select "#quota-meter .quota-state", 0, "normal needs no word"
    assert_select "#quota-meter .quota-bar.quota-ok.quota-tone-neutral[aria-hidden=true]", 1, "the bar is decoration"
    assert_select "#quota-meter [role=meter]", 0
    assert_select "#quota-plan-link[href=?]", admin_plan_path(anchor: "choose-plan"), "Upgrade"
    assert_select "#quota-meter", text: /no limit/, count: 0
  end

  test "approaching, then Limit reached at the limit (no grace send), and over it after a downgrade" do
    sent(8)
    get admin_root_path
    assert_select "#quota-meter .quota-bar.quota-approaching.quota-tone-warning"
    assert_select "#quota-meter .quota-text", /8 of 10 clients this month\s*·\s*2 left/
    assert_select "#quota-resets", "Pro has no client limit. Resets Dec 1."
    sent(2)
    get admin_root_path
    assert_select "#quota-meter .quota-bar.quota-blocked.quota-tone-danger"
    assert_select "#quota-meter .quota-text", /10 of 10 clients this month\s*·\s*Limit reached/
    assert_select "#quota-resets", "New clients wait until Dec 1, or upgrade to keep going."

    sent(1) # sent on a bigger plan, then downgraded mid-period
    get admin_root_path
    assert_select "#quota-meter .quota-text", /11 of 10 clients this month\s*·\s*Limit reached/, "the real count"
    assert_match(/width: 100%/, css_select("style").map(&:text).join)
  end

  test "a plan with no limit shows no card while all is well; a plan without sending says so" do
    sent(42)
    limits(nil)
    get admin_root_path
    assert_select "#quota-meter", 0, "nothing to act on"
    limits(0)
    get admin_root_path
    assert_select "#quota-not-included", "Serving clients isn't included on Free."
    assert_select "#quota-plan-link[href=?]", admin_plan_path(anchor: "choose-plan")
  end

  test "a trial leads with its days left and Keep; its last 3 days add what Free allows" do
    @business.update!(plan: plans(:pro), billing_status: "trialing", trial_plan: plans(:pro), trial_ends_at: Time.utc(2026, 12, 2, 15))
    get admin_root_path
    assert_select "section#quota-meter[aria-label=Trial] .quota-label", "Pro trial"
    assert_select "#quota-meter .quota-text", /9 days left\s*·\s*ends Dec 2/
    assert_select "#quota-plan-link[href=?]", admin_plan_path(anchor: "choose-plan"), "Keep Pro"
    assert_select "#quota-meter .quota-bar.quota-tone-success"
    assert_select "#quota-count", 0, "no client count on a trial"
    assert_select "#quota-trial-then", 0
    @business.update!(trial_ends_at: Time.utc(2026, 11, 25, 17))
    get admin_root_path
    assert_select "#quota-meter .quota-bar.quota-tone-warning"
    assert_select "#quota-trial-then", "Then Free: 10 clients a month, 2 people."
  end

  test "on a paid plan with no limit, a failed payment and a cancellation ending show; all else doesn't" do
    @business.update!(plan: plans(:pro), billing_status: "active")
    get admin_root_path
    assert_select "#quota-meter", 0
    @business.update!(billing_status: "past_due")
    get admin_root_path
    assert_select "section#quota-meter[aria-label=Billing] #quota-billing", "Payment failed"
    assert_select "#quota-plan-link[href=?]", admin_plan_path(anchor: "billing"), "Update card"
    assert_select "#quota-count", 0

    # After the grace period the business is on Free: the alert, with Free's meter under it.
    sent(3)
    @business.update!(plan: plans(:free))
    get admin_root_path
    assert_select "#quota-billing", "Renewal not paid"
    assert_select "#quota-meter .quota-text", "You're on Free until a payment goes through."
    assert_select "#quota-count", "3 of 10"
    assert_select "#quota-plan-link", 1, "one link: Update card"

    # A cancellation shows from 7 days before the plan ends, with Keep.
    @business.update!(plan: plans(:pro), billing_status: "active")
    as_business(@business) do
      Subscription.create!(stripe_subscription_id: "sub_#{SecureRandom.hex(4)}", plan: plans(:pro), interval: "monthly",
                           status: "active", cancel_at_period_end: true, current_period_end: 10.days.from_now)
    end
    get admin_root_path
    assert_select "#quota-meter", 0, "ten days out, nothing yet"
    as_business(@business) { Subscription.last.update!(current_period_end: 5.days.from_now) }
    get admin_root_path
    assert_select "section#quota-meter[aria-label=Plan] #quota-ending", "Pro until Nov 28"
    assert_select "#quota-plan-link[href=?]", admin_plan_path(anchor: "billing"), "Keep Pro"
    assert_select "#quota-meter .quota-text", "You cancelled; then you're on Free. Nothing is deleted."
  end

  test "an Admin sees a trial's days and Plan, not Keep, and no upgrade wording at the limit" do
    sign_in_as member_with_role(:admin)
    @business.update!(plan: plans(:pro), billing_status: "trialing", trial_plan: plans(:pro), trial_ends_at: Time.utc(2026, 12, 2, 15))
    get admin_root_path
    assert_select "#quota-plan-link[href=?]", admin_plan_path, "Plan"
    @business.update!(plan: plans(:free), billing_status: "active", trial_ends_at: nil)
    sent(10)
    get admin_root_path
    assert_select "#quota-resets", "New clients wait until Dec 1."
  end

  test "a limit of one: nearly used from the start, with one left; then reached" do
    limits(1)
    get admin_root_path
    assert_select "#quota-meter .quota-text", /0 of 1 client this month\s*·\s*1 left/
    sent(1)
    get admin_root_path
    assert_select "#quota-meter .quota-text", /1 of 1 client this month\s*·\s*Limit reached/
  end

  test "past due shows the plan it's on now; a suspended business's refusal page has no meter" do
    sent(2)
    @business.update!(plan: plans(:starter), billing_status: "past_due", billing_cycle_anchor: Time.utc(2026, 10, 10, 15))
    get admin_root_path
    assert_select "#quota-billing", "Payment failed"
    assert_select "#quota-meter .quota-text", "Update your card to keep Starter."

    @business.update!(suspended_at: Time.current)
    get admin_root_path
    assert_response :forbidden
    assert_select "#quota-meter", 0
    assert_select "#quota-plan-link", 0
  end

  test "after a plan change mid-period: the new plan's label and limit, with the period then in force, as Settings → Plan shows" do
    sent(7)
    @business.update!(plan: plans(:starter), billing_status: "active", billing_cycle_anchor: Time.utc(2026, 10, 10, 15))
    get admin_plan_path
    assert_select "#quota-meter .quota-label", "Starter plan"
    assert_select "#quota-meter .quota-text", /7 of 30 clients this billing period/
    assert_select "#quota-resets", "Resets Dec 10"
    assert_select "#usage-resets", /Dec 10/
    as_business(@business) { assert_equal 7, UsagePeriod.for(@business).clients_served }
    assert_select "#quota-count", "7 of 30"
    assert_select "#limit-clients_served dd", "7 of 30"
  end

  test "who sees it: business settings (Owners, Admins), not office access alone; Upgrade only for buyers" do
    get admin_root_path
    assert_select "#quota-meter"
    admin = member_with_role(:admin)
    sign_in_as admin
    get admin_root_path
    assert_select "#quota-plan-link[href=?]", admin_plan_path, "Plan", "an Admin sees the plan but can't buy"

    tech = member_with_role(:technician)
    sign_in_as tech
    get admin_my_day_path
    assert_response :success
    assert_select "#quota-meter", 0

    @business.update!(plan_overrides: { "features" => { "custom_roles" => true }, "limits" => { "team_members" => nil } })
    office = member_with_role(:technician)
    settings = member_with_role(:technician)
    as_business(@business) do
      @business.business_users.find_by!(user: office).update!(role: "custom", role_id: Role.create!(name: "Office", permissions: %w[office]).id)
      @business.business_users.find_by!(user: settings).update!(role: "custom", role_id: Role.create!(name: "Settings", permissions: %w[business_settings]).id)
    end
    sign_in_as office
    get admin_quotes_path
    assert_select "#quota-meter", 0, "office access alone doesn't show it (owner, 2026-12-14)"
    sign_in_as settings
    get admin_catalog_items_path
    assert_select "#quota-plan-link[href=?]", admin_plan_path
  end

  test "operators viewing as a member see it by that member's rules" do
    sent(2, business: businesses(:two))
    sign_in_operator
    post ops_business_impersonation_path(businesses(:two)), params: { member: business_users(:two).uid, reason: "Ticket: how many clients are left" }
    get admin_root_path
    assert_select "#quota-count", "2 of 10"
    assert_select "#quota-plan-link"
  end

  test "another business's usage is never shown" do
    sent(4, business: businesses(:two))
    sent(1)
    get admin_root_path
    assert_select "#quota-count", "1 of 10"
  end

  test "one count of clients served per page, shared with Home's allowance line and the notices" do
    sent(4)
    [ admin_root_path, admin_quotes_path, admin_plan_path ].each do |path|
      counts = []
      callback = ->(*, payload) { counts << payload[:sql] if payload[:sql].match?(/FROM "usage_events"/) }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get path }
      assert_response :success
      assert_equal 1, counts.size, "#{path}: #{counts}"
    end
  end
end
