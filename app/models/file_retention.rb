# #625: how long a business keeps its photos and attachments (the files StorageUsage counts),
# and the deletions that free space: the daily run of the retention policy and "Clean up the
# oldest 10%". Only photos and attachments are ever deleted; quotes, invoices, payments, clients,
# jobs and their PDFs never are. Team profile photos count but are never deleted here
# (StorageUsage::KEPT), and neither is anything on open work: a draft or unanswered quote, an
# open job or visit (or a visit on an open job), an unpaid invoice or an open request, until that
# work is closed, so nothing a client is still looking at goes missing.
#
# A deleted file goes through ADR 0033's pipeline: its attachment goes at once, its stored copy
# 30 days later (StoragePurge).
#
#   FileRetention.change!(business, 365, by: user)   # a shorter policy waits WAIT before deleting
#   FileRetention.preview(business, days: 365)       # => Batch: what it would delete now
#   FileRetention.run!(business)                     # daily (StorageDailyJob)
#   FileRetention.oldest_tenth(business)             # => Batch for "Clean up the oldest 10%"
#   FileRetention.delete!(business, batch, kind: "cleanup", by: user)
module FileRetention
  OPTIONS = { 30 => "30 days", 90 => "90 days", 180 => "6 months", 365 => "1 year", 730 => "2 years", 1095 => "3 years" }.freeze
  DEFAULT = 1095
  # A shorter policy's first deletion waits this long, and Owners are emailed about it.
  WAIT = 7.days
  CLEANUP_SHARE = 10 # percent of the bytes used

  # What a deletion would take: the attachments, how many distinct files and the space they free.
  Batch = Data.define(:attachment_ids, :files, :bytes) do
    def empty? = attachment_ids.empty?
  end
  EMPTY = Batch.new(attachment_ids: [], files: 0, bytes: 0)

  def self.label(days) = OPTIONS.fetch(days.to_i) { "#{days} days" }

  # Statuses whose files are never deleted while they last.
  OPEN_WORK = {
    "Visit" => "r.status IN ('scheduled', 'in_progress') OR EXISTS (SELECT 1 FROM jobs j WHERE j.id = r.job_id AND j.status IN ('unscheduled', 'scheduled', 'in_progress'))",
    "Job" => "r.status IN ('unscheduled', 'scheduled', 'in_progress')",
    "Quote" => "r.status IN ('draft', 'sent', 'changes_requested')",
    "Invoice" => "r.status IN ('draft', 'sent', 'partially_paid')",
    "ServiceRequest" => "r.status IN ('new', 'in_progress')"
  }.freeze

  # The attachments these rules may delete for a business, attached before `before`, oldest first.
  def self.deletable_sql(business_id, before: nil)
    conn = ActiveRecord::Base.connection
    StorageUsage::COUNTED.except(*StorageUsage::KEPT).map do |type, (table, names)|
      where = [ "a.record_type = #{conn.quote(type)}", "a.name IN (#{names.map { conn.quote(_1) }.join(", ")})",
                "r.business_id = #{Integer(business_id)}", "NOT (#{OPEN_WORK.fetch(type)})" ]
      where << "a.created_at < #{conn.quote(before.utc)}" if before
      "SELECT a.id, a.blob_id, a.created_at FROM active_storage_attachments a JOIN #{table} r ON r.id = a.record_id WHERE #{where.join(" AND ")}"
    end.join(" UNION ALL ")
  end

  # [attachment id, blob id, bytes of the file and its resized copies], oldest first.
  def self.deletable(business, before: nil)
    ActiveRecord::Base.connection.select_rows(deletable_rows_sql(business.id, before:)).map { |id, blob_id, bytes| [ id.to_i, blob_id.to_i, bytes.to_i ] }
  end

  def self.deletable_rows_sql(business_id, before:)
    <<~SQL
      SELECT d.id, d.blob_id, b.byte_size + COALESCE((
        SELECT SUM(vb.byte_size) FROM active_storage_variant_records vr
          JOIN active_storage_attachments va ON va.record_type = 'ActiveStorage::VariantRecord' AND va.record_id = vr.id
          JOIN active_storage_blobs vb ON vb.id = va.blob_id
        WHERE vr.blob_id = d.blob_id), 0)
      FROM (#{deletable_sql(business_id, before:)}) d JOIN active_storage_blobs b ON b.id = d.blob_id
      ORDER BY d.created_at, d.id
    SQL
  end

  def self.batch(rows)
    return EMPTY if rows.empty?

    files = rows.uniq { _2 }
    Batch.new(attachment_ids: rows.map(&:first), files: files.size, bytes: files.sum(&:last))
  end

  # What a policy of `days` would delete today.
  def self.preview(business, days:) = batch(deletable(business, before: days.to_i.days.ago))

  # "Clean up the oldest 10%": the oldest deletable files until they add up to a tenth of the
  # space used (by size, not by count).
  def self.oldest_tenth(business)
    target = Entitlements.for(business).used(:storage_bytes) * CLEANUP_SHARE / 100
    return EMPTY unless target.positive?

    freed = 0
    seen = Set.new
    rows = deletable(business).take_while do |_, blob_id, bytes|
      next true if seen.include?(blob_id)
      next false if freed >= target

      seen << blob_id
      freed += bytes
      true
    end
    batch(rows)
  end

  # Owners and Admins choose the policy. A longer one (or the same) applies now and drops a
  # shorter one waiting; a shorter one starts after WAIT, and Owners are emailed. Returns :now,
  # :waiting or :unchanged.
  def self.change!(business, days, by:)
    days = Integer(days)
    raise ArgumentError, "Unknown retention policy #{days}" unless OPTIONS.key?(days)

    business.with_lock do
      if days >= business.file_retention_days
        next :unchanged if days == business.file_retention_days && business.file_retention_next_days.nil?

        business.update_columns(file_retention_days: days, file_retention_next_days: nil, file_retention_next_at: nil)
        :now
      elsif days == business.file_retention_next_days
        :unchanged
      else
        starts_at = WAIT.from_now
        business.update_columns(file_retention_next_days: days, file_retention_next_at: starts_at)
        batch = preview(business, days:)
        StorageMailer.notify_owners(business, :retention_shortened, days:, starts_at:, files: batch.files, bytes: batch.bytes, by_name: by&.full_name)
        :waiting
      end
    end
  end

  # The daily run for one business: a waiting shorter policy takes over once its day comes, then
  # files older than the policy go. Logged when anything was deleted. Returns the cleanup or nil.
  def self.run!(business)
    if business.file_retention_next_at && business.file_retention_next_at <= Time.current
      business.update_columns(file_retention_days: business.file_retention_next_days, file_retention_next_days: nil, file_retention_next_at: nil)
    end
    days = business.file_retention_days
    batch = batch(deletable(business, before: days.days.ago))
    delete!(business, batch, kind: "retention", days:) unless batch.empty?
  end

  # Deletes the batch's attachments (ADR 0033: stored copies 30 days later), logs it and counts
  # the business's use again. Returns the StorageCleanup.
  def self.delete!(business, batch, kind:, by: nil, days: nil)
    Tenancy.with_business(business) do
      StorageUsage.batched { ActiveStorage::Attachment.where(id: batch.attachment_ids).includes(:record).find_each(&:purge_later) }
      cleanup = StorageCleanup.create!(kind:, files_count: batch.files, bytes: batch.bytes, retention_days: days, user: by)
      StoragePurge.log("#{kind} for business #{business.id}: #{batch.files} files (#{StorageUsage.size(batch.bytes)})")
      StorageUsage.refresh!(business)
      cleanup
    end
  end
end
