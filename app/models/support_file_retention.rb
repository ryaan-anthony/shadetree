# #625: screenshots on support tickets don't count toward any business's storage. Operators see
# their total in the console and choose how long they're kept (OPTIONS); the daily run
# (StorageDailyJob) deletes older ones through ADR 0033's pipeline and logs every run in the
# audit log.
module SupportFileRetention
  OPTIONS = FileRetention::OPTIONS
  KEY = "support_file_retention_days".freeze

  def self.days = PlatformSetting.get(KEY).to_i

  def self.change!(days, operator:, request: nil)
    days = Integer(days)
    raise ArgumentError, "Unknown retention #{days}" unless OPTIONS.key?(days)

    from = self.days
    PlatformSetting.set!(KEY, days)
    AuditEntry.record!(operator:, action: "support_files.retention_changed", request:, from:, to: days) if from != days
    days
  end

  def self.attachments = ActiveStorage::Attachment.where(record_type: "SupportMessage", name: "files")

  # Every support file: how many and their size.
  def self.totals
    count, bytes = attachments.joins(:blob).pick(Arel.sql("COUNT(*)"), Arel.sql("COALESCE(SUM(active_storage_blobs.byte_size), 0)"))
    [ count.to_i, bytes.to_i ]
  end

  # Deletes support files older than the setting. Returns [files, bytes].
  # Deletes support files older than the setting. Every run is logged, nothing deleted too, so the
  # console's "Last run" is the last run; a run that fails partway logs what it did first.
  # Returns [files, bytes].
  def self.run!
    days = self.days
    files = bytes = 0
    Tenancy.across_businesses(reason: "support files older than the operators' retention setting") do
      attachments.where(created_at: ...days.days.ago).includes(:blob).find_each do |attachment|
        size = attachment.blob.byte_size
        attachment.purge_later
        files += 1
        bytes += size
      end
    ensure
      AuditEntry.record!(operator: nil, operator_email: "system", action: "support_files.purged", files:, bytes:, days:)
      StoragePurge.log("support files older than #{days} days: #{files} (#{StorageUsage.size(bytes)})")
    end
    [ files, bytes ]
  end
end
