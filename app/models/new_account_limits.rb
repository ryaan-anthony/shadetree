# #673 (owner, D3, 2026-12-12): until a business is 14 days old or on a paid plan, it can email
# clients 20 times a day (its own day, in its time zone). Every client email counts (sends,
# automations, visit emails, receipts), not the owner's test email. One over the limit isn't
# dropped: it's held (EmailMessage hold_reason "daily_limit") and ReleaseHeldEmailsJob sends it
# the next day, oldest first, within that day's limit. CCs are capped for everyone
# (QuoteSendForm::MAX_CC).
module NewAccountLimits
  DAYS = 14
  EMAILS_PER_DAY = 20
  PAID = %w[active past_due comped].freeze # Billing::PlanResolver's statuses for a paying (or comped) business

  def self.applies?(business, at: Time.current) = business.created_at > at - DAYS.days && !business.billing_status.in?(PAID)

  # How many more client emails can go today, or nil when there's no limit.
  def self.remaining_today(business)
    return unless applies?(business)

    since = business.time_zone.now.beginning_of_day
    sent = Tenancy.with_business(business) do
      EmailMessage.where.not(kind: "test_message").where.not(status: "held").where("COALESCE(released_at, created_at) >= ?", since).count
    end
    [ EMAILS_PER_DAY - sent, 0 ].max
  end

  def self.reached?(business) = remaining_today(business)&.zero? || false

  # What staff are told when their send waits for tomorrow.
  def self.held_notice(what, to)
    "New accounts can email clients #{EMAILS_PER_DAY} times a day, and today's are used. #{what} goes to #{to} tomorrow. " \
      "The limit ends #{DAYS} days after you joined, or when you choose a paid plan."
  end
end
