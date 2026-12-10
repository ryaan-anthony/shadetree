# #617: "Need more time? Add 7 days": the Owner's one self-serve trial extension
# (Billing::TrialExtension). The link from Settings → Plan or the 3-day reminder opens this confirm
# page; only its POST extends. Owners only; support viewing as a member can't.
class Admin::TrialExtensionsController < Admin::BaseController
  impersonation :blocked
  requires_permission :billing

  REFUSALS = {
    taken: "You've already added %{days} days to this trial. It can be extended once.",
    not_trialing: "There's no trial running to extend.",
    closed: "This business can't extend its trial right now.",
    no_client_served: "You can add %{days} days once you've served your first client: sent a quote, booked a visit or sent an invoice."
  }.freeze

  def show
    @business = current_business
    @refusal = Billing::TrialExtension.refusal(@business)
  end

  def create
    business = current_business
    unless Billing::TrialExtension.extend!(business)
      return redirect_to admin_trial_extension_path, alert: refusal_message(Billing::TrialExtension.refusal(business.reload) || :taken)
    end

    Analytics.track("Trial Extended", request:) # #617, MKT-04: once per business, after the extension committed
    redirect_to admin_plan_path, notice: "Done. Your #{business.trial_plan.name} trial now ends on #{business.trial_ends_at.in_time_zone(business.time_zone).to_date.to_fs(:long)}."
  end

  helper_method def refusal_message(reason) = format(REFUSALS.fetch(reason), days: Billing::TrialExtension::DAYS)
end
