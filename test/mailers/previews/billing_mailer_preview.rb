# BIL-05 and #617: emails to a business's Owners about its trial and plan, for the demo business
# (bin/rails db:seed). Previews render what each would say today, whatever the business's state.
class BillingMailerPreview < ActionMailer::Preview
  # #617: day 1's tip. Sent only while no client has been served, so it's empty for the seeded
  # demo business: add ?business=<uid> for one made in development that hasn't.
  def trial_first_steps = BillingMailer.with(business:, user:).trial_first_steps

  # #617: the mid-trial tip: activity so far and a feature not tried yet.
  def trial_midway = BillingMailer.with(business:, user:).trial_midway

  # #616, #617: the 3-day reminder (with "Need more time?" when the business qualifies) and the 1-day one.
  def trial_ending_3_days = BillingMailer.with(business:, user:, days_left: 3).trial_ending
  def trial_ending_1_day = BillingMailer.with(business:, user:, days_left: 1).trial_ending

  def moved_to_free = BillingMailer.with(business:, user:, from_plan: "Pro", from_plan_key: "pro", reason: "trial_ended").moved_to_free

  private

  # A trialing copy, in memory only: nothing is saved.
  def business
    @business ||= (Business.find_by(uid: params[:business].to_s) || Business.order(:id).first).tap do |b|
      pro = Plan.find_by(key: "pro") || b.plan
      b.assign_attributes(billing_status: "trialing", trial_plan: pro, trial_ends_at: b.trial_ends_at&.future? ? b.trial_ends_at : 3.days.from_now)
    end
  end

  def user = business.owner
end
