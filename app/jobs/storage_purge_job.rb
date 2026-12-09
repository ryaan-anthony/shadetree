# ADR 0033: purges one stored file now (StoragePurge.immediately, and files with their own
# schedule), and logs it. Not tied to a business: it must run even if the business is deleted meanwhile.
class StoragePurgeJob < ApplicationJob
  queue_as :default

  discard_on ActiveJob::DeserializationError # already gone
  retry_on ActiveRecord::Deadlocked, attempts: 10, wait: :polynomially_longer

  before_enqueue { self.business_id = nil }

  def perform(blob, reason) = StoragePurge.purge!(blob, reason:)
end
