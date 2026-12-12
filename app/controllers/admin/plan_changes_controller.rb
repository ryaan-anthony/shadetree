# #622: choosing a lower plan on Settings → Plan opens one page first: everything over the new
# plan's limits (people, automations, locations, storage) and what turns off, with the owner's
# choices (who stays, which location stays active). Confirming saves the choices on the business.
# A lower paid plan is then scheduled in Stripe for the end of the paid period (by the plans' rank,
# Billing::Checkout.scheduled_switch?); Free goes on to the portal's cancel-at-period-end, and
# anything else to Stripe as the plan's own button does. The choices apply when the new plan
# takes effect (PlanDowngrade). DELETE keeps the current plan: the scheduled change is undone.
class Admin::PlanChangesController < Admin::BillingController
  impersonation :blocked # billing
  requires_permission :billing
  content_security_policy do |policy|
    policy.form_action :self, "https://checkout.stripe.com", "https://billing.stripe.com"
  end

  before_action :set_choice, only: %i[new create]

  def new
    @summary = downgrade.summary(to: @plan)
    @subscription = Tenancy.with_business(current_business) { current_business.subscription }
  end

  def create
    downgrade.choose!(to: @plan, keep: params[:keep], location: params[:location])
    if Billing::Checkout.scheduled_switch?(current_business, @plan)
      subscription = billing.schedule_downgrade!(@plan, @interval)
      redirect_to admin_plan_path, notice: "You'll move to #{@plan.name} on #{(subscription.scheduled_change_at || subscription.current_period_end).in_time_zone(current_business.time_zone).to_date.to_fs(:long)}. Until then everything keeps working."
    else
      redirect_to billing.choose(@plan, @interval), allow_other_host: true, status: :see_other
    end
  rescue PlanDowngrade::InvalidChoice => error
    @keep = Array(params[:keep]).compact_blank
    @summary = downgrade.summary(to: @plan, keep: @keep, location: params[:location])
    @subscription = Tenancy.with_business(current_business) { current_business.subscription }
    flash.now[:alert] = error.message
    render :new, status: :unprocessable_content
  end

  # Keep the current plan: undoes a scheduled downgrade and forgets the choices.
  def destroy
    billing.keep_current_plan!
    redirect_to admin_plan_path, notice: "You're staying on #{current_business.reload.plan.name}."
  end

  private

  def downgrade = @downgrade ||= PlanDowngrade.new(current_business)

  # Only a listed plan lower than the business's; anything else goes back to the plans.
  def set_choice
    @plan = Plan.listed.find_by(key: params[:plan].to_s)
    @interval = params[:interval].to_s.presence_in(Plan::INTERVALS.keys) || "monthly"
    return if @plan && PlanDowngrade.lower?(current_business, from: current_business.plan, to: @plan)

    redirect_to admin_plan_path
  end
end
