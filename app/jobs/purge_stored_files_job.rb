# ADR 0033: daily, purges the files people deleted StoragePurge::DELAY (30 days) ago, unless one
# was attached again meanwhile. Each file and the run's total are logged; one that fails is
# reported and tried again the next day.
class PurgeStoredFilesJob < ApplicationJob
  queue_as :default

  def perform
    purged = kept = bytes = 0
    StoredFilePurge.due.includes(:blob).find_each do |pending|
      blob = pending.blob
      size = blob.byte_size
      if StoragePurge.purge!(blob, reason: "deleted on #{pending.created_at.to_date.iso8601}")
        purged += 1
        bytes += size
      else
        kept += 1
      end
    rescue StandardError => error
      Rails.error.report(error, context: { blob_id: pending.blob_id })
    end
    StoragePurge.log("purge run: #{purged} files purged (#{ActiveSupport::NumberHelper.number_to_human_size(bytes)}), #{kept} kept")
  end
end
