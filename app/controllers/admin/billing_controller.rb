# BIL-04: the Owner's billing actions, all on Stripe's hosted pages: choosing a plan (Checkout,
# or the portal to confirm a switch), "Manage billing" (the customer portal) and the return from
# Checkout. Owners only (the billing permission); support viewing as a member can't open them.
# A suspended business's Owner can still open the portal (to cancel), nothing else
# (Admin::BaseController#refuse_suspended_business).
class Admin::BillingController < Admin::BaseController
  impersonation :blocked
  requires_permission :billing

  # PLT-13: Billing's forms post here and are redirected to Stripe's portal.
  content_security_policy do |policy|
    policy.form_action :self, "https://checkout.stripe.com", "https://billing.stripe.com"
  end

  CONFIRMING = "Your payment is being confirmed. Your plan will update in a minute or two."

  rescue_from(Billing::Checkout::NotOffered) { redirect_to admin_plan_path, alert: "That plan isn't available." }
  rescue_from Stripe::StripeError, StripeGateway::NotConfigured, Billing::Checkout::Unavailable do |error|
    Rails.error.report(error, handled: true, context: { business_id: current_business.id })
    redirect_to admin_plan_path, alert: "Billing isn't available right now. Please try again in a few minutes, or contact us."
  end

  # GET: Settings → Billing (owner, 2026-12-14): the plan as billed, what needs doing (a failed
  # payment, a cancellation, a scheduled move), and Stripe's portal for the card, invoices and
  # cancelling. Only for a business with a billing history; others go to Plan.
  def show
    @business = current_business
    return redirect_to(admin_plan_path) if @business.stripe_customer_id.blank?

    @subscription = Tenancy.with_business(@business) { @business.subscription }
  end

  # POST: plan and interval chosen on Settings → Plan. A lower plan goes through its summary first
  # (#622), however the request was made.
  def checkout
    plan = Plan.find_by(key: params[:plan].to_s)
    if plan && PlanDowngrade.lower?(current_business, from: current_business.plan, to: plan)
      return redirect_to(new_admin_plan_change_path(plan: plan.key, interval: params[:interval].to_s.presence_in(Plan::INTERVALS.keys) || "monthly"))
    end

    redirect_to billing.choose(plan, params[:interval].to_s), allow_other_host: true, status: :see_other
  end

  # POST: "Manage billing" or "Update payment method".
  def portal
    redirect_to billing.portal(flow: params[:flow] == "payment" ? :payment : nil), allow_other_host: true, status: :see_other
  end

  # GET: back from Checkout. If the subscription can't be read yet, the webhook applies it; the
  # Owner is never told anything that suggests paying again.
  def done
    subscription = begin
      billing.complete!(params[:session_id])
    rescue Stripe::StripeError, StripeGateway::NotConfigured, Billing::SubscriptionSync::Mismatch => error
      Rails.error.report(error, handled: true, context: { business_id: current_business.id })
      nil
    end
    if subscription&.live?
      redirect_to admin_plan_path, notice: "Thanks! You're on #{subscription.plan&.name || current_business.reload.plan.name} now."
    else
      redirect_to admin_plan_path, notice: CONFIRMING
    end
  end

  private

  # Links Stripe sends the Owner back to: on APP_HOST when it's set (production), else this host.
  def url_options_for_stripe = ENV["APP_HOST"].present? ? { host: ENV["APP_HOST"], protocol: "https" } : {}

  def billing
    Billing::Checkout.new(current_business, plan_url: admin_plan_url(**url_options_for_stripe), return_url: admin_billing_done_url(**url_options_for_stripe))
  end
end
