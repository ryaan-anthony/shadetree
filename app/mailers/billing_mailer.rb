# BIL-05: telling a business's Owners about its plan: a trial about to end, and a move to Free
# (trial over, subscription ended, renewal unpaid after the grace period, comp ended). One email
# per Owner. Stripe sends receipts and failed-payment emails itself.
class BillingMailer < ApplicationMailer
  helper BillingHelper # #616: what changes on Free, in the business's own numbers
  # Queued once the surrounding transaction (the business's lock) commits, never before.
  # tips: true (#617's trial tips) leaves out Owners who chose "Stop these tips".
  def self.notify_owners(business, action, tips: false, **)
    users = business.business_users.active.owners.includes(:user).map(&:user).reject(&:deleted?)
    users = users.reject(&:trial_tips_off?) if tips
    ActiveRecord.after_all_transactions_commit do
      users.each { with(business:, user: _1, **).public_send(action).deliver_later }
    end
  end

  def trial_ending
    @business, @user, @days_left = params.values_at(:business, :user, :days_left)
    return if @business.billing_status != "trialing" # subscribed since it was queued

    @plan = @business.trial_plan
    @changes = Billing::PlanChanges.new(from: @plan, to: Plan.default!, business: @business)
    # #617: "Need more time? Add 7 days", with the 3-day reminder, while the business qualifies.
    @extension = @days_left > 1 && Billing::TrialExtension.eligible?(@business)
    # #616: the date, not a countdown.
    ends_on = @business.trial_ends_at.in_time_zone(@business.time_zone).to_date
    mail to: @user.email, subject: "Your #{@plan.name} trial for #{@business.name} ends on #{I18n.l(ends_on, format: :short)}"
  end

  # #617: day 1's tip, only while no client has been served: the setup steps (SetupChecklist's,
  # which follow the workflow) and a link to the checklist on Home.
  def trial_first_steps
    @business, @user = params.values_at(:business, :user)
    return unless tips_wanted? && !Billing::TrialExtension.served_a_client?(@business)

    @steps = Tenancy.with_business(@business) { SetupChecklist.new(@business).required.reject(&:done).map { [ _1.title, _1.text ] } }
    tips_mail @business.quotes_on? ? "Send your first quote in 5 minutes" : "Book your first job in 5 minutes"
  end

  # #617: the mid-trial tip: what the business has done so far and a feature it hasn't tried.
  def trial_midway
    @business, @user = params.values_at(:business, :user)
    return unless tips_wanted?

    @plan = @business.trial_plan || @business.plan
    @progress = Billing::TrialTips::Progress.new(@business)
    tips_mail "Your #{@plan.name} trial so far, and one thing to try"
  end

  def moved_to_free
    @business, @user, @from_plan, @reason = params.values_at(:business, :user, :from_plan, :reason)
    @free = Plan.default!
    # #616: what changed, against the plan it left (an email queued before from_plan_key says it generally).
    from = Plan.find_by(key: params[:from_plan_key]) if params[:from_plan_key]
    @changes = Billing::PlanChanges.new(from:, to: @free, business: @business) if from
    mail to: @user.email, subject: "#{@business.name} is now on #{@free.name}"
  end

  # BIL-05 (#579): a smaller plan took effect and the team was brought within it: who was
  # deactivated (and how many open visits each left unassigned) and which invitations were
  # withdrawn. Plain values, worked out when it happened.
  def team_reduced
    @business, @user, @plan_name, @limit, @deactivated, @withdrawn, @still_over =
      params.values_at(:business, :user, :plan_name, :limit, :deactivated, :withdrawn, :still_over)
    subject = @still_over ? "New quotes and visits are on hold for #{@business.name}" : "#{@business.name}'s team now fits your #{@plan_name} plan"
    mail to: @user.email, subject:
  end

  private

  # Still trialing (not subscribed since it was queued), the Owner hasn't stopped tips, and the
  # footer has the postal address marketing email needs.
  def tips_wanted? = @business.billing_status == "trialing" && !@user.trial_tips_off? && Billing::TrialTips.postal_address.present?

  # The one-click "Stop these tips" link, in the email and as List-Unsubscribe (RFC 8058: a POST
  # to it turns tips off, without a sign-in).
  def tips_mail(subject)
    @stop_url = trial_tips_stop_url(token: @user.trial_tips_token)
    headers["List-Unsubscribe"] = "<#{@stop_url}>"
    headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
    mail to: @user.email, subject: "#{subject} · #{@business.name}"
  end
end
