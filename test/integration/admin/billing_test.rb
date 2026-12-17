require "test_helper"

# BIL-04: Owners choose a plan on Stripe Checkout, switch or cancel in the customer portal, and
# come back with the new plan active. Admins see the plan, not the billing actions.
class Admin::BillingTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    Billing::PlanSync.new.run!
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def subscribe(plan = plans(:pro), interval: "monthly")
    customer = with_stripe_customer(@business)
    id = stripe.add_subscription(customer:, plan:, interval:)
    Billing::SubscriptionSync.refresh!(@business, id)
    id
  end

  test "an Owner chooses a plan and interval and is sent to Stripe Checkout, as a new customer named for the business" do
    get admin_plan_path
    assert_select "#choose-pro form[action='#{admin_billing_checkout_path}'][data-turbo=false]", 2
    assert_select "#choose-free", /Your plan/
    assert_select "#choose-plan #choose-pro form", 2, "each plan's card has its buttons, one per interval (owner, 2026-12-14)"
    # Round 2 (owner, 2026-12-14): one status line, the cards straight after; the recommended plan's
    # button is the one primary; no comparison table, no usage strip, no billing on this page.
    assert_select "#choose-plan button.btn-primary", 2, "Upgrade to Pro, monthly and yearly"
    assert_select "#choose-pro button.btn-primary", 2
    assert_select "#plan-status", /You're on Free · 0 of 10 clients this month · resets/
    assert_select "#compare-plans", 1, "an empty anchor, so links in emails sent before still land on the plans"
    assert_select "#compare-plans *", 0
    assert_select "table, #plan-usage, #billing", 0
    assert_select "#renewal-terms", /\APaid plans renew until you cancel; no refunds for partial periods\./
    assert_select "#settings-nav a", { text: "Billing", count: 0 }, "no Billing tab before any payment"
    assert_match "form-action 'self' https://checkout.stripe.com https://billing.stripe.com", response.headers["Content-Security-Policy"]

    post admin_billing_checkout_path, params: { plan: "pro", interval: "yearly" }

    session = stripe.checkout_sessions.values.sole
    assert_redirected_to session[:url]
    assert_equal 303, response.status
    customer = stripe.customers.values.sole
    assert_equal({ business_uid: @business.uid }, customer[:metadata])
    assert_equal [ @business.name, nil ], customer.values_at(:name, :email), "no personal details are sent"
    assert_equal customer[:id], @business.reload.stripe_customer_id
    notice = session.dig(:custom_text, :submit, :message) # Terms §6, by the Subscribe button
    assert_match "renews automatically every year", notice
    assert_match "We don't refund partial periods, including unused months of a yearly plan.", notice
    assert_equal({ terms_of_service: "required" }, session[:consent_collection], "agreement to the Terms is required and recorded by Stripe")
    assert_equal({ enabled: false }, session[:managed_payments], "Shadetree is the seller, so Stripe's merchant of record is off for the session")
    acceptance = session.dig(:custom_text, :terms_of_service_acceptance, :message)
    assert_includes acceptance, "(#{request.base_url}/terms)", "the Terms of this app's own host, not production's"
    assert_match "automatic renewal", acceptance
    assert_equal LegalDocument.terms.current.version, session.dig(:metadata, :terms_version_in_force)
    yearly = stripe.prices.find { _1[:lookup_key] == "shadetree_pro_yearly" }
    assert_equal [ { price: yearly[:id], quantity: 1 } ], session[:line_items]
    assert_equal [ "subscription", customer[:id], @business.uid, { enabled: true } ], session.values_at(:mode, :customer, :client_reference_id, :automatic_tax)
    assert_equal "#{admin_billing_done_url}?session_id={CHECKOUT_SESSION_ID}", session[:success_url]
    assert_equal admin_plan_url, session[:cancel_url]

    post admin_billing_checkout_path, params: { plan: "business", interval: "monthly" }
    assert_equal 1, stripe.customers.size, "one customer per business"
  end

  test "subscribing during a trial keeps the rest of it when 48 hours or more are left (BIL-05)" do
    @business.update_columns(trial_plan_id: plans(:business).id, trial_ends_at: 5.days.from_now, billing_status: "trialing")
    post admin_billing_checkout_path, params: { plan: "pro", interval: "monthly" }
    assert_equal @business.trial_ends_at.to_i, stripe.checkout_sessions.values.last[:subscription_data][:trial_end]

    @business.update_columns(trial_ends_at: 47.hours.from_now)
    post admin_billing_checkout_path, params: { plan: "pro", interval: "monthly" }
    assert_nil stripe.checkout_sessions.values.last[:subscription_data][:trial_end]
  end

  test "cancelling before the trial's first payment cancels the payment, not the trial (owner, 2026-12-16)" do
    ends = 9.days.from_now.change(usec: 0)
    @business.update_columns(trial_plan_id: plans(:pro).id, trial_ends_at: ends, billing_status: "trialing")
    customer = with_stripe_customer(@business)
    id = stripe.add_subscription(customer:, plan: plans(:pro), status: "trialing", trial_end: ends.to_i)
    Billing::SubscriptionSync.refresh!(@business, id)
    assert_equal "active", @business.reload.billing_status

    stripe.subscriptions[id][:cancel_at_period_end] = true # the portal's cancel
    Billing::SubscriptionSync.refresh!(@business, id)
    assert_equal "canceled", stripe.subscriptions[id][:status], "ended now: nothing was paid"
    assert_equal [ plans(:pro), "trialing", ends ], @business.reload.values_at(:plan, :billing_status, :trial_ends_at)

    get admin_plan_path
    assert_select "#trial-status", /9 days left/
    assert_select "#choose-pro form[action='#{admin_billing_checkout_path}'] button.btn-primary", "Keep Pro"
    assert_select "#quota-meter #quota-trial-days", "9 days left"
    get admin_billing_path
    assert_select "#billing-plan", "Pro trial"
    assert_select "#billing-trial", /runs until/

    post admin_billing_checkout_path, params: { plan: "pro", interval: "monthly" }
    assert_equal ends.to_i, stripe.checkout_sessions.values.last[:subscription_data][:trial_end], "Keep Pro again keeps the same trial"
  end

  test "a higher plan chosen in the trial and cancelled before paying goes back to the trial's plan at once (owner, 2026-12-16)" do
    @business.update_columns(trial_plan_id: plans(:pro).id, trial_ends_at: 9.days.from_now, billing_status: "trialing")
    id = stripe.add_subscription(customer: with_stripe_customer(@business), plan: plans(:business), status: "trialing")
    Billing::SubscriptionSync.refresh!(@business, id)
    assert_equal plans(:business), @business.reload.plan

    stripe.subscriptions[id][:cancel_at_period_end] = true
    Billing::SubscriptionSync.refresh!(@business, id)
    assert_equal [ plans(:pro), "trialing" ], @business.reload.values_at(:plan, :billing_status)
  end

  test "a trial subscription cancelled for an operator's deletion, or after the business's own trial, runs to Stripe's end" do
    customer = with_stripe_customer(@business)
    @business.update_columns(trial_plan_id: plans(:pro).id, trial_ends_at: 9.days.from_now, billing_status: "trialing")
    marked = stripe.add_subscription(customer:, plan: plans(:pro), status: "trialing", cancel_at_period_end: true, metadata: { Billing::DELETION_MARK => "1" })
    Billing::SubscriptionSync.refresh!(@business, marked)
    assert_equal "trialing", stripe.subscriptions[marked][:status], "the deletion can still be undone"

    stripe.subscriptions[marked][:status] = "canceled"
    Billing::SubscriptionSync.refresh!(@business, marked)
    @business.update_columns(trial_ends_at: 1.hour.ago)
    over = stripe.add_subscription(customer:, plan: plans(:pro), status: "trialing", cancel_at_period_end: true)
    Billing::SubscriptionSync.refresh!(@business, over)
    assert_equal "trialing", stripe.subscriptions[over][:status], "no trial to go back to"
    assert_equal "Pro", @business.reload.plan.name
  end

  test "back from Checkout, the new plan is active at once" do
    post admin_billing_checkout_path, params: { plan: "pro", interval: "monthly" }
    session = stripe.checkout_sessions.values.sole
    id = stripe.add_subscription(customer: session[:customer], plan: plans(:pro))
    session.merge!(status: "complete", subscription: id)

    get admin_billing_done_path(session_id: session[:id])

    assert_redirected_to admin_plan_path
    assert_equal "Thanks! You're on Pro now.", flash[:notice]
    assert_equal plans(:pro), @business.reload.plan
    follow_redirect!
    assert_select "#current-plan", /You're on Pro/
    assert_select "#plan-status", /You're on Pro · \$49 a month · renews/
    assert_select "#plan-status a[href=?]", admin_billing_path, "Billing"
    assert_select "#settings-nav a[href=?]", admin_billing_path, "Billing"
    get admin_billing_path
    assert_select "#billing h2", "Pro · $49.00 a month, billed monthly"
    assert_select "#billing", /Renews on/
    assert_select "#billing form[action='#{admin_billing_portal_path}']", 1
    assert_select "#billing form[action='#{admin_billing_portal_path}'] button", /Manage billing/
    assert_match "form-action 'self' https://checkout.stripe.com https://billing.stripe.com", response.headers["Content-Security-Policy"]
  end

  test "Billing stays for a business that paid before and is back on Free, for its old invoices" do
    @business.update!(stripe_customer_id: "cus_before")
    get admin_billing_path
    assert_response :success
    assert_select "#billing h2", "Free · nothing to pay"
    assert_select "#billing form[action='#{admin_billing_portal_path}'] button", /View invoices/
    assert_select "#billing-actions a[href=?]", admin_plan_path, "Choose a plan"
    @business.update!(stripe_customer_id: nil)
    get admin_billing_path
    assert_redirected_to admin_plan_path
  end

  test "a session that isn't finished or isn't this business's changes nothing" do
    with_stripe_customer(@business)
    other = stripe.create_checkout_session(customer: "cus_other", status: "complete")
    stripe.checkout_sessions[other.id][:status] = "complete"
    stripe.checkout_sessions[other.id][:subscription] = stripe.add_subscription(customer: "cus_other", plan: plans(:business))

    get admin_billing_done_path(session_id: other.id)
    get admin_billing_done_path(session_id: "nonsense")

    assert_match "being confirmed", flash[:notice]
    assert_equal plans(:free), @business.reload.plan
  end

  test "with a subscription, choosing another plan or interval confirms the switch in the portal, and Free cancels there" do
    id = subscribe
    get admin_plan_path
    assert_select "#choose-pro", /Your plan/
    assert_select "#choose-pro form", 1, "the other interval"
    assert_select "#choose-business form", /Switch to Business/

    post admin_billing_checkout_path, params: { plan: "business", interval: "yearly" }

    portal = stripe.portal_sessions.last
    assert_redirected_to portal[:url]
    confirm = portal[:flow_data][:subscription_update_confirm]
    assert_equal id, confirm[:subscription]
    assert_equal [ { id: "si_#{id}", price: stripe.prices.find { _1[:lookup_key] == "shadetree_business_yearly" }[:id], quantity: 1 } ], confirm[:items]
    assert_equal stripe.portal_configurations.sole.id, portal[:configuration]
    assert_empty stripe.checkout_sessions

    # #622: a lower plan goes through its summary first, however it's asked for.
    post admin_billing_checkout_path, params: { plan: "free", interval: "monthly" }
    assert_redirected_to new_admin_plan_change_path(plan: "free", interval: "monthly")
    post admin_plan_change_path, params: { plan: "free", interval: "monthly" }
    assert_equal({ type: "subscription_cancel", subscription_cancel: { subscription: id },
                   after_completion: { type: "redirect", redirect: { return_url: admin_plan_url } } }, stripe.portal_sessions.last[:flow_data])
  end

  test "Manage billing opens the customer portal; a cancelled plan says when it ends" do
    id = subscribe
    stripe.subscriptions[id][:cancel_at_period_end] = true
    Billing::SubscriptionSync.refresh!(@business, id)
    get admin_plan_path
    assert_select "#plan-status", /Pro until .*, then Free/
    # Keeping it is offered on Plan too (owner, 2026-12-16), on the plan's card, as on Billing.
    assert_select "#choose-pro form[action='#{admin_billing_portal_path}'] button.btn-primary#keep-pro-monthly", "Keep Pro"
    get admin_billing_path
    assert_select "#billing", /Cancelled: your plan runs until .*then you're on Free/
    assert_select "#billing-actions form[action='#{admin_billing_portal_path}'] button.btn-primary", "Keep Pro"

    post admin_billing_portal_path
    assert_redirected_to stripe.portal_sessions.last[:url]
    assert_equal [ @business.stripe_customer_id, admin_plan_url ], stripe.portal_sessions.last.values_at(:customer, :return_url)
    post admin_billing_portal_path, params: { flow: "payment" }
    assert_equal "payment_method_update", stripe.portal_sessions.last[:flow_data][:type]
  end

  test "Admins see the plan but not billing actions; only Owners can use them" do
    admin = member_with_role(:admin, business: @business)
    sign_in admin
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_plan_path
    assert_response :success
    assert_select "#choose-plan", 0
    assert_select "#plan-status", /Only .* can change the plan/
    assert_select "#settings-nav a", { text: "Billing", count: 0 }
    sign_out admin

    assert_permission_matrix(owner: true, admin: false, technician: false) { get admin_billing_path }
    assert_permission_matrix(owner: true, admin: false, technician: false) { post admin_billing_portal_path }
    assert_permission_matrix(owner: true, admin: false, technician: false) { post admin_billing_checkout_path, params: { plan: "pro" } }
    assert_permission_matrix(owner: true, admin: false, technician: false) { get admin_billing_done_path }
  end

  test "a new Owner takes over the same billing" do
    subscribe
    successor = users(:two)
    @business.business_users.create!(user: successor, role: "owner", active: true)
    @business.business_users.find_by(user: users(:one)).update!(role: "admin")
    sign_in successor
    post switch_admin_business_path, params: { business: @business.uid }

    post admin_billing_portal_path

    assert_equal @business.stripe_customer_id, stripe.portal_sessions.last[:customer]
    assert_empty stripe.customers, "no new customer"
  end

  test "when Stripe isn't reachable or set up, the Owner is told plainly" do
    stripe.fail_with = Stripe::APIConnectionError.new("down")
    post admin_billing_checkout_path, params: { plan: "pro", interval: "monthly" }
    assert_redirected_to admin_plan_path
    assert_match "Billing isn't available right now", flash[:alert]

    stripe.fail_with = nil
    stripe.prices.clear
    post admin_billing_checkout_path, params: { plan: "pro", interval: "monthly" }
    assert_match "Billing isn't available right now", flash[:alert]
  end

  test "an unknown plan, Free with nothing to cancel, a hidden plan or an unknown interval isn't available" do
    plans(:business).update!(public: false)
    [ { plan: "nope", interval: "monthly" }, { plan: "free", interval: "monthly" }, { plan: "pro", interval: "weekly" },
      { plan: "pro" }, { plan: "business", interval: "monthly" } ].each do |params|
      post admin_billing_checkout_path, params: params
      assert_redirected_to admin_plan_path
      assert_equal "That plan isn't available.", flash[:alert], params.inspect
    end
    plans(:pro).update!(annual_price_cents: 0)
    post admin_billing_checkout_path, params: { plan: "pro", interval: "yearly" }
    assert_equal "That plan isn't available.", flash[:alert]
    assert_empty stripe.checkout_sessions
  end

  test "a live subscription Stripe has that hasn't reached us yet sends the Owner to the portal, not a second Checkout" do
    customer = with_stripe_customer(@business)
    id = stripe.add_subscription(customer:, plan: plans(:pro))

    post admin_billing_checkout_path, params: { plan: "business", interval: "monthly" }

    assert_empty stripe.checkout_sessions
    assert_equal id, stripe.portal_sessions.last[:flow_data][:subscription_update_confirm][:subscription]
    assert_equal plans(:pro), @business.reload.plan
  end

  test "back from Checkout, a failed lookup says the payment is being confirmed, never to pay again" do
    with_stripe_customer(@business)
    stripe.fail_with = Stripe::APIConnectionError.new("down")
    get admin_billing_done_path(session_id: "cs_test1")
    assert_redirected_to admin_plan_path
    assert_equal "Your payment is being confirmed. Your plan will update in a minute or two.", flash[:notice]
    assert_nil flash[:alert]
  end

  test "Stripe's return links use APP_HOST when it's set" do
    ENV["APP_HOST"] = "app.getshadetree.com"
    post admin_billing_checkout_path, params: { plan: "pro", interval: "monthly" }
    session = stripe.checkout_sessions.values.sole
    assert_equal [ "https://app.getshadetree.com/admin/plan/billing/done?session_id={CHECKOUT_SESSION_ID}", "https://app.getshadetree.com/admin/plan" ],
                 session.values_at(:success_url, :cancel_url)
  ensure
    ENV.delete("APP_HOST")
  end

  test "a suspended business's Owner can see the plan and open the portal, nothing else; others can't" do
    subscribe
    @business.suspend!(reason: "spam")
    get admin_plan_path
    assert_response :success
    assert_select "#choose-plan", 0
    post admin_billing_portal_path
    assert_redirected_to stripe.portal_sessions.last[:url]
    post admin_billing_checkout_path, params: { plan: "business", interval: "monthly" }
    assert_response :forbidden
    get admin_billing_path
    assert_response :success, "Billing stays open to cancel"
    get admin_root_path
    assert_select "#business-suspended a[href='#{admin_billing_path}']"

    admin = member_with_role(:admin, business: @business)
    sign_in admin
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_plan_path
    assert_response :forbidden
  end
end

# BIL-05: what Owners see of a trial and a failing renewal.
class Admin::BillingLifecycleTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  test "a trial shows its days left on the plan page, and a banner in its last days" do
    @business.update_columns(trial_plan_id: plans(:business).id, trial_ends_at: 5.days.from_now)
    Billing::PlanResolver.apply!(@business)
    get admin_plan_path
    # Round 2 (owner, 2026-12-14): one line.
    assert_select "#plan-status .badge", "Business trial"
    assert_select "#trial-status", /\A5 days left · ends .+ · nothing to pay until you choose\z/
    assert_select "#billing-banner", 0
    @business.update_columns(trial_ends_at: 2.days.from_now)
    get admin_root_path
    assert_select "#billing-banner", /Business trial ends on/
    @business.update_columns(trial_ends_at: 3.days.from_now)
    get admin_plan_path
    assert_select "#plan-status", { text: /isn't billed through Shadetree/, count: 0 }
  end

  test "a trial says what changes on Free, from the plans, in this business's own numbers and overrides (#484, #616)" do
    plans(:business).update!(features: plans(:business).features.merge("automations" => true, "message_templates" => true, "custom_roles" => true))
    travel_to Time.utc(2026, 11, 10, 15) do
      @business.update_columns(trial_plan_id: plans(:business).id, trial_ends_at: 5.days.from_now)
      Billing::PlanResolver.apply!(@business)
      get admin_plan_path
      # Round 2 (owner, 2026-12-14): only what would change for this business, on the Free card;
      # a new business under every limit, with nothing turned on, sees nothing.
      assert_select "#trial-on-free", 0
      assert_select "#choose-free form", 0, "Free starts by itself; there's no way to leave the trial early (owner, 2026-12-01)"
      assert_select "#choose-business form button", { text: "Keep Business", count: 2 }, "the trial's plan can be kept (#616)"
      assert_select "#choose-plan button.btn-primary", { count: 2 }, "only Keep is primary, once per interval"

      as_business(@business) { 2.times { |i| Invitation.create!(email: "crew#{i}@example.com", role: "technician", invited_by: users(:one)) } }
      as_business(@business) { UsageEvent.insert_all(Array.new(10) { |i| { business_id: @business.id, kind: "quote_sent", subject_type: "Quote", subject_id: i + 1, client_id: i + 1, occurred_at: Time.current, created_at: Time.current, updated_at: Time.current } }) }
      Business.where(id: @business.id).update_all(storage_bytes_used: 3.gigabytes)
      get admin_plan_path
      assert_select "#choose-free #trial-on-free > p", "On Free after Nov 15, you'd lose:"
      assert_select "#trial-on-free li", 3, "clients, team and storage: the three this business would feel"
      assert_select "#trial-on-free li", "Clients served a month: unlimited on Business, 10 on Free. You've served 10 this month. New clients would wait until Dec 1, 2026; the ones you've served keep working."
      # #579: what the day would do: invitations go first, newest first; owners never.
      assert_select "#trial-on-free li", "Team members: unlimited on Business, 2 on Free. You have 3, counting you and pending invitations. On that day 1 pending invitation (crew1@example.com) would be withdrawn."
      assert_select "#trial-on-free li", "Photos and attachments: 150 GB on Business, 1 GB on Free. You use 3 GB. New ones couldn't be added until there's room for them."
      # #637 review: Free starts by itself, so the downgrade warnings leave it to the list above
      assert_select "#team-downgrade-free", 0
      assert_select "#storage-downgrade-free", 0

      # a trial ending next month: Free's count starts afresh then
      @business.update_columns(trial_ends_at: 25.days.from_now)
      get admin_plan_path
      assert_select "#trial-on-free li", "Clients served a month: unlimited on Business, 10 on Free. You've served 10 this month; Free counts each month from the 1st."

      # overrides apply on Free too, as Entitlements resolves them
      @business.update!(plan_overrides: { "limits" => { "team_members" => 5 }, "features" => { "automations" => true } })
      get admin_plan_path
      assert_select "#trial-on-free li", { text: /Team members/, count: 0 }, "an override is this business's size on any plan, so nothing changes"
      assert_select "#trial-on-free li", { text: /automations/i, count: 0 }
      assert_select "#trial-on-free li", { text: /Powered by|templates|Custom roles|locations/, count: 0 }, "features it doesn't use aren't listed"
    end
  end

  test "the banner in a trial's last days says what changes on Free, with Keep and See plans (#616)" do
    @business.update_columns(trial_plan_id: plans(:pro).id, trial_ends_at: 2.days.from_now)
    Billing::PlanResolver.apply!(@business)
    get admin_root_path
    assert_select "#billing-banner p", /Your Pro trial ends on .+ If you don't choose a plan, you move to Free that day, with nothing to pay\. On Free: 10 clients a month, 2 people, and 1 GB of photos and attachments\. Editable message templates, automations, and custom roles turn off, and “Powered by Shadetree” returns\. Nothing is deleted\./
    assert_select "#billing-banner a[href='#{admin_plan_path(anchor: "choose-plan")}']", "Keep Pro"
    assert_select "#billing-banner a[href='#{admin_plan_path(anchor: "choose-plan")}']", "See plans"
    assert_select "#billing-banner", { text: /hurry|only \d+ days|last chance/i, count: 0 }, "calm: the date, no countdown"
    assert_select "#billing-banner #billing-banner-summary.max-sm\\:hidden"
    assert_select "#billing-banner a#billing-banner-what-changes.sm\\:hidden[href='#{admin_plan_path(anchor: "choose-free")}']", "What changes"
  end

  test "Keep Pro from a trial email opens the plan page with Pro and the chosen cycle picked out (#617)" do
    @business.update_columns(trial_plan_id: plans(:pro).id, trial_ends_at: 3.days.from_now)
    Billing::PlanResolver.apply!(@business)
    get admin_plan_path(keep: "pro", interval: "yearly")
    assert_select "#choose-pro.ring-offset-2.ring-canopy"
    assert_select "#choose-free.ring-canopy", 0
    assert_select "#interval-yearly[checked]"
    assert_select "#choose-pro form input[name=interval][value=yearly]", 1
    assert_select "#choose-pro form button", { text: "Keep Pro", count: 2 }
    get admin_plan_path(keep: "pro", interval: "monthly")
    assert_select "#interval-yearly[checked]", 0
    get admin_plan_path
    assert_select "#choose-pro.ring-offset-2", 0, "only a Keep link from an email adds the extra ring"
  end

  test "a failing renewal shows a banner on every page for Owners, with a way to update the card" do
    customer = with_stripe_customer(@business)
    id = stripe.add_subscription(customer:, plan: plans(:pro), status: "past_due")
    Billing::SubscriptionSync.refresh!(@business, id)
    get admin_root_path
    assert_select "#billing-banner a[href='#{admin_billing_path}']", /Update payment/
    get admin_plan_path
    assert_select "#past-due", /Update your card by/
    assert_select "#past-due a[href=?]", admin_billing_path, "Go to Billing"
    get admin_billing_path
    assert_select "#past-due", /Update your card by/
    assert_select "#billing-actions form[action='#{admin_billing_portal_path}'] input[name=flow][value=payment]"

    admin = member_with_role(:admin, business: @business)
    sign_in admin
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_root_path
    assert_select "#billing-banner", 0, "Owners only"
  end

  test "after the grace period the banner says the plan is on Free until a payment goes through" do
    customer = with_stripe_customer(@business)
    id = stripe.add_subscription(customer:, plan: plans(:pro), status: "past_due")
    Billing::SubscriptionSync.refresh!(@business, id)
    travel 8.days do
      BillingChecksJob.perform_now
      get admin_root_path
      assert_select "#billing-banner", /renewal wasn't paid, so you're on Free/
      assert_select "#billing-banner", { text: /to keep your plan/, count: 0 }
    end
  end
end
