# #673: sends new accounts' client email held over a day's limit (NewAccountLimits), oldest first,
# within the new day's limit (all of it once the limit no longer applies). Hourly
# (config/recurring.yml), so the next day's run after the business's midnight sends them. A
# business waiting for Shadetree's check, or suspended, is skipped.
class ReleaseHeldEmailsJob < ApplicationJob
  queue_as :default

  def perform
    ids = Tenancy.across_businesses(reason: "release emails held over a new account's daily limit (#673)") { EmailMessage.held_for_limit.distinct.pluck(:business_id) }
    Business.where(id: ids, active: true, send_review_requested_at: nil).find_each do |business|
      Tenancy.with_business(business) { EmailMessage.transaction { EmailMessage.release_held!(business, EmailMessage.held_for_limit) } }
    rescue StandardError => e # one business's problem doesn't stop the rest
      Rails.error.report(e, handled: true, context: { business_id: business.id })
    end
  end
end
