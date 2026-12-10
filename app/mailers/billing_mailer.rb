# BIL-05: telling a business's Owners about its plan: a trial about to end, and a move to Free
# (trial over, subscription ended, renewal unpaid after the grace period, comp ended). One email
# per Owner. Stripe sends receipts and failed-payment emails itself.
class BillingMailer < ApplicationMailer
  helper BillingHelper # #616: what changes on Free, in the business's own numbers
  # Queued once the surrounding transaction (the business's lock) commits, never before.
  def self.notify_owners(business, action, **)
    users = business.business_users.active.owners.includes(:user).map(&:user).reject(&:deleted?)
    ActiveRecord.after_all_transactions_commit do
      users.each { with(business:, user: _1, **).public_send(action).deliver_later }
    end
  end

  def trial_ending
    @business, @user, @days_left = params.values_at(:business, :user, :days_left)
    return if @business.billing_status != "trialing" # subscribed since it was queued

    @plan = @business.trial_plan
    @changes = Billing::PlanChanges.new(from: @plan, to: Plan.default!, business: @business)
    # #616: the date, not a countdown.
    ends_on = @business.trial_ends_at.in_time_zone(@business.time_zone).to_date
    mail to: @user.email, subject: "Your #{@plan.name} trial for #{@business.name} ends on #{I18n.l(ends_on, format: :short)}"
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
end
