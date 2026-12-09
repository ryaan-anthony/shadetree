# #625: daily. Counts every business's photos and attachments again (StorageUsage), runs each
# business's retention policy (FileRetention), then the operators' policy for support files
# (SupportFileRetention). One business's problem is reported and never stops the rest.
class StorageDailyJob < ApplicationJob
  queue_as :default

  def perform
    StorageUsage.reconcile_all!
    Business.where(active: true).find_each do |business|
      Tenancy.with_business(business) { FileRetention.run!(business) }
    rescue StandardError => error
      Rails.error.report(error, context: { business_id: business.id, job: self.class.name })
    end
    SupportFileRetention.run!
  end
end
