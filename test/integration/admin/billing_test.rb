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
    assert_select "#compare-plans tfoot", 0
    # Owner, 2026-12-14: on Free the recommended plan is the status card's one button; the full
    # comparison is collapsed, and a link to it opens it (open-on-hash).
    assert_select "#current-plan form[action='#{admin_billing_checkout_path}'] #upgrade-recommended.btn-primary", "Upgrade to Pro for $49 a month"
    assert_select "#current-plan form input[name=plan][value=pro]"
    assert_select "details#compare-details[data-controller=open-on-hash]:not([open]) #compare-plans"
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
    assert_select "#billing", /\$49.00 a month, billed monthly\. Renews on/
    assert_select "#billing form[action='#{admin_billing_portal_path}']", 1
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
    assert_select "#billing", /Cancelled: your plan runs until .*then you're on Free/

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
    assert_select "#billing", /Only .* can change the plan or billing/
    sign_out admin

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
    get admin_root_path
    assert_select "#business-suspended a[href='#{admin_plan_path}']"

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
    assert_select "#trial-status", /Business trial: 5 days left/
    assert_select "#trial-status", /If you do nothing, you move to Free that day by itself: no card needed, nothing to pay/
    assert_select "#billing-banner", 0
    @business.update_columns(trial_ends_at: 2.days.from_now)
    get admin_root_path
    assert_select "#billing-banner", /Business trial ends on/
    @business.update_columns(trial_ends_at: 3.days.from_now)
    get admin_plan_path
    assert_select "#trial-status", /first payment is on/
    assert_select "#billing", { text: /isn't billed through Shadetree/, count: 0 }
    @business.update_columns(trial_ends_at: 47.hours.from_now)
    get admin_plan_path
    assert_select "#trial-status", /the trial ends and billing starts straight away/
  end

  test "a trial says what changes on Free, from the plans, in this business's own numbers and overrides (#484, #616)" do
    plans(:business).update!(features: plans(:business).features.merge("automations" => true, "message_templates" => true, "custom_roles" => true))
    travel_to Time.utc(2026, 11, 10, 15) do
      @business.update_columns(trial_plan_id: plans(:business).id, trial_ends_at: 5.days.from_now)
      Billing::PlanResolver.apply!(@business)
      get admin_plan_path
      assert_select "#trial-on-free > p", /What changes on Free on Nov 15, 2026, if you don't choose a plan/
      assert_select "#trial-on-free li", "Clients served a month: unlimited on Business, 10 on Free. You've served 0 this month."
      assert_select "#trial-on-free li", "Team members: unlimited on Business, 2 on Free. It's just you so far."
      assert_select "#trial-on-free li", "Photos and attachments: 150 GB on Business, 1 GB on Free. You haven't added any yet."
      assert_select "#trial-on-free li", "“Powered by Shadetree” returns on your client pages and emails."
      assert_select "#trial-on-free li", "Automations turn off. You haven't turned any on."
      assert_select "#trial-on-free li", /\ACustom roles turn off\. People who have one keep it/
      assert_select "#trial-on-free li", "Unlimited locations: not included on Free."
      assert_select "#trial-on-free li", { text: /Active automations/, count: 0 }, "said once, with automations"
      assert_select "#trial-on-free li", /\ANothing is deleted/
      assert_select "#choose-free form", 0, "Free starts by itself; there's no way to leave the trial early (owner, 2026-12-01)"
      assert_select "#choose-business form button", { text: "Keep Business", count: 2 }, "the trial's plan can be kept (#616)"
      assert_select "#choose-plan button.btn-primary", { count: 2 }, "only Keep is primary, once per interval"
      assert_select "#current-plan #keep-trial-plan.btn-primary", "Keep Business for $99 a month"
      assert_select "#upgrade-recommended", 0

      as_business(@business) { 2.times { |i| Invitation.create!(email: "crew#{i}@example.com", role: "technician", invited_by: users(:one)) } }
      as_business(@business) { UsageEvent.insert_all(Array.new(10) { |i| { business_id: @business.id, kind: "quote_sent", subject_type: "Quote", subject_id: i + 1, client_id: i + 1, occurred_at: Time.current, created_at: Time.current, updated_at: Time.current } }) }
      Business.where(id: @business.id).update_all(storage_bytes_used: 3.gigabytes)
      get admin_plan_path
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
    end
  end

  test "the banner in a trial's last days says what changes on Free, with Keep and See plans (#616)" do
    @business.update_columns(trial_plan_id: plans(:pro).id, trial_ends_at: 2.days.from_now)
    Billing::PlanResolver.apply!(@business)
    get admin_root_path
    assert_select "#billing-banner p", /Your Pro trial ends on .+ If you don't choose a plan, you move to Free that day, with nothing to pay\. On Free: 10 clients a month, 2 people, and 1 GB of photos and attachments\. Editable message templates, automations, and custom roles turn off, and “Powered by Shadetree” returns\. Nothing is deleted\./
    assert_select "#billing-banner a[href='#{admin_plan_path(anchor: "choose-plan")}']", "Keep Pro"
    assert_select "#billing-banner a[href='#{admin_plan_path(anchor: "compare-plans")}']", "See plans"
    assert_select "#billing-banner", { text: /hurry|only \d+ days|last chance/i, count: 0 }, "calm: the date, no countdown"
    assert_select "#billing-banner #billing-banner-summary.max-sm\\:hidden"
    assert_select "#billing-banner a#billing-banner-what-changes.sm\\:hidden[href='#{admin_plan_path(anchor: "trial-on-free")}']", "What changes"
  end

  test "Keep Pro from a trial email opens the plan page with Pro and the chosen cycle picked out (#617)" do
    @business.update_columns(trial_plan_id: plans(:pro).id, trial_ends_at: 3.days.from_now)
    Billing::PlanResolver.apply!(@business)
    get admin_plan_path(keep: "pro", interval: "yearly")
    assert_select "#choose-pro.ring-offset-2.ring-canopy"
    assert_select "#choose-free.ring-canopy", 0
    assert_select "#interval-yearly[checked]"
    assert_select "#keep-trial-plan-yearly", "Keep Pro for $490 a year"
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
    assert_select "#billing-banner a[href='#{admin_plan_path(anchor: "billing")}']", /Update payment/
    get admin_plan_path
    assert_select "#past-due", /update your card by/
    assert_select "#billing form[action='#{admin_billing_portal_path}'] input[name=flow][value=payment]"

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
