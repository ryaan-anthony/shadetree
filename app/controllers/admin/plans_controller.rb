# Settings → Plan (BIL-01): the business's plan, what it includes and how much is used, next to
# the other plans. Owners choose a plan, or manage billing, on Stripe's hosted pages (BIL-04,
# Admin::BillingController); Admins see the plan only.
class Admin::PlansController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :read_only # billing and plans
  requires_permission :business_settings
  follow_business_link only: :show # #617: the trial emails' links name their business

  # PLT-13: this page's forms post to us and are redirected to Stripe's Checkout or portal.
  content_security_policy do |policy|
    policy.form_action :self, "https://checkout.stripe.com", "https://billing.stripe.com"
  end

  def show
    @business = current_business
    @entitlements = @business.entitlements
    # A hidden plan the business is on still shows, in its place.
    @plans = (Plan.listed.to_a | [ @business.plan ]).sort_by { [ _1.position, _1.id ] }
    @subscription = Tenancy.with_business(@business) { @business.subscription }
    # #617: "Need more time? Add 7 days", for Owners while the business qualifies.
    @extension_offer = can?(:billing) && !impersonation && Billing::TrialExtension.eligible?(@business)
    forget_abandoned_choices
  end

  private

  # #622: downgrade choices saved on the summary but not followed by a change (the owner backed
  # out of Stripe's page) are forgotten once Stripe has had time to tell us. A change that's
  # scheduled, or a cancellation at the period's end for Free, keeps them.
  def forget_abandoned_choices
    choices = @business.downgrade_choices
    return if impersonation || !can?(:billing) || choices.blank? || Time.zone.parse(choices["chosen_at"].to_s).to_i > 10.minutes.ago.to_i

    pending = @subscription&.scheduled_plan&.key || ("free" if @subscription&.live? && @subscription.cancel_at_period_end)
    @business.update_columns(downgrade_choices: {}) unless pending == choices["plan"]
  end
end
