# #617: the trial's two tips emails to Owners, product guidance rather than account notices, each
# sent once per business from HOUR on its day in the business's time zone (as TrialReminders):
#
# - "first_steps", day 1 (the day after the business was set up): the setup steps to a first
#   client served, only while it hasn't served one;
# - "midway", day 7: what the business has done so far and one feature of the trial's plan it
#   hasn't tried yet. Left out when the trial is so short that it would come with or after the
#   3-day reminder.
#
# Nothing is sent after subscribing (or when comped: anything but "trialing"), once the trial has
# ended, to an Owner who chose "Stop these tips" (users.trial_tips_off), while
# PLATFORM_POSTAL_ADDRESS is unset (logged), or more than STALE late
# (a trial an operator gave an older business, or checks that were down): such a step is marked
# done without sending. businesses.trial_tips_sent holds the steps done.
module Billing::TrialTips
  STEPS = { "first_steps" => 1, "midway" => 7 }.freeze
  HOUR = Billing::TrialReminders::HOUR
  STALE = 1.day

  # The platform's postal address, which marketing email must carry (the tips footer). Without it
  # the tips aren't sent at all (NTF-01, the operations runbook).
  def self.postal_address = ENV["PLATFORM_POSTAL_ADDRESS"].to_s.squish.presence

  # HOUR on the local date `day` days after the business was set up.
  def self.due_at(business, step)
    date = business.created_at.in_time_zone(business.time_zone).to_date + STEPS.fetch(step)
    business.local_time(date, "#{HOUR}:00")
  end

  # The next time a step not yet done is due, for billing_check_at (PlanResolver).
  def self.next_due(business, after:)
    return unless business.trial_ends_at

    STEPS.keys.filter_map do |step|
      at = due_at(business, step)
      at if at > after && at < business.trial_ends_at && !business.trial_tips_sent.include?(step)
    end.min
  end

  def self.send_due!(business, at: Time.current)
    return unless business.billing_status == "trialing" && business.trial_ends_at && business.trial_ends_at > at

    STEPS.each_key do |step|
      due = due_at(business, step)
      next if business.trial_tips_sent.include?(step) || due > at

      business.update_columns(trial_tips_sent: business.trial_tips_sent + [ step ])
      next if at > due + STALE || skip?(business, step, due)
      unless postal_address
        Rails.logger.warn("[trial tips] #{step} not sent for business #{business.id}: PLATFORM_POSTAL_ADDRESS isn't set")
        next
      end

      BillingMailer.notify_owners(business, step == "first_steps" ? :trial_first_steps : :trial_midway, tips: true)
    end
  end

  def self.skip?(business, step, due)
    case step
    when "first_steps" then Billing::TrialExtension.served_a_client?(business)
    when "midway" then due >= Billing::TrialReminders.due_at(business, Billing::TrialReminders::DAYS.max)
    end
  end
end
