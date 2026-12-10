# #617: "Need more time? Add 7 days": an Owner may extend the business's own trial once, by DAYS,
# while it's running, the business is open, and it has served at least one client (a quote sent,
# a visit scheduled or an invoice sent, as #615's meter counts them, ever). Offered on Settings →
# Plan and in the 3-day reminder; the link opens a confirm page, and only its POST extends.
#
# Extending moves trial_ends_at, stamps trial_extended_at (once per business, for the funnel),
# clears trial_reminded_days so the 3-day and 1-day reminders come again before the new end,
# records a "trial_self_extended" BillingEvent (operators see it in the billing history; an
# operator's "Trial changed" is a different kind) and works the plan out again.
#
#   Billing::TrialExtension.eligible?(business)  # => true
#   Billing::TrialExtension.extend!(business)    # => true once, then false
module Billing::TrialExtension
  DAYS = 7

  # Why it isn't offered, or nil when it is: :taken, :not_trialing, :closed, :no_client_served.
  def self.refusal(business, at: Time.current)
    return :taken if business.trial_extended_at
    return :not_trialing unless business.billing_status == "trialing" && business.trial_ends_at && business.trial_ends_at > at
    return :closed if !business.active? || business.suspended?
    return :no_client_served unless served_a_client?(business)

    nil
  end

  def self.eligible?(business, at: Time.current) = refusal(business, at:).nil?

  # Any client ever served: one indexed lookup on the usage events.
  def self.served_a_client?(business) = Tenancy.with_business(business) { UsageEvent.where.not(client_id: nil).exists? }

  # The trial's end after an extension, for the confirm page.
  def self.new_end(business) = business.trial_ends_at + DAYS.days

  # Extends under the business's lock (a double click, two Owners or the hourly check can't make
  # it twice). True when it extended; false when it isn't eligible (any more).
  def self.extend!(business, at: Time.current)
    extended = false
    business.with_lock do
      next unless eligible?(business, at:)

      ends_at = new_end(business)
      business.update!(trial_ends_at: ends_at, trial_extended_at: at, trial_reminded_days: nil)
      Billing::PlanResolver.apply!(business, at:)
      Tenancy.with_business(business) do
        BillingEvent.record!("trial_self_extended", at:, details: { "plan" => business.trial_plan&.name, "days" => DAYS,
                                                                    "ends_on" => ends_at.in_time_zone(business.time_zone).to_date.iso8601 })
      end
      extended = true
    end
    extended
  end
end
