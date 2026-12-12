# #625: how long a business keeps its photos and attachments (the files StorageUsage counts),
# and the deletions that free space: the daily run of the retention policy and "Clean up the
# oldest 10%". Only photos and attachments are ever deleted; quotes, invoices, payments, clients,
# jobs and their PDFs never are.
#
# It works file by file, not record by record: a file is often held by several records (a request
# photo copied onto its quote and job). A file goes only when every record of the business holding
# it can lose it, and then it leaves all of them at once, so the space it frees is real. A record
# can't lose it while it's open work (a draft or unanswered quote, an open job or visit, a visit on
# an open job, an unpaid invoice, an open request), while it's a team profile photo
# (StorageUsage::KEPT), or, for the policy, while it was attached there more recently than the
# policy's cut-off. A file's age is that of its newest holding.
#
# A deleted file goes through ADR 0033's pipeline: its attachments go at once, its stored copy 30
# days later (StoragePurge).
#
#   FileRetention.change!(business, 365, by: user)   # a shorter policy waits WAIT before deleting
#   FileRetention.preview(business, days: 365)       # => Batch: what it would delete now
#   FileRetention.run!(business)                     # daily (StorageDailyJob)
#   FileRetention.oldest_tenth(business)             # => Batch for "Clean up the oldest 10%"
#   FileRetention.delete!(business, batch.blob_ids, kind: "cleanup", by: user)
module FileRetention
  OPTIONS = { 30 => "30 days", 90 => "90 days", 180 => "6 months", 365 => "1 year", 730 => "2 years", 1095 => "3 years" }.freeze
  DEFAULT = 1095
  # A shorter policy's first deletion waits this long, and Owners are emailed about it.
  WAIT = 7.days
  CLEANUP_SHARE = 10 # percent of the bytes used
  SLICE = 100 # files deleted at a time, each slice its own transaction

  # Files a deletion would take: their ids, how many and the space they free (with resized copies).
  Batch = Data.define(:blob_ids, :files, :bytes) do
    def empty? = blob_ids.empty?
  end
  EMPTY = Batch.new(blob_ids: [], files: 0, bytes: 0)

  def self.label(days) = OPTIONS.fetch(days.to_i) { "#{days} days" }

  def self.connection = ActiveRecord::Base.connection
  def self.list(values) = values.map { connection.quote(_1) }.join(", ")

  # SQL true while a holding record (r) is open work, from each model's own statuses.
  def self.open_work_sql(type)
    case type
    when "Visit" then "r.status IN (#{list(Visit::OPEN_STATUSES)}) OR EXISTS (SELECT 1 FROM jobs j WHERE j.id = r.job_id AND j.status IN (#{list(Job::OPEN_STATUSES)}))"
    when "Job" then "r.status IN (#{list(Job::OPEN_STATUSES)})"
    when "Quote" then "r.status IN (#{list(Quote::UNANSWERED_STATUSES)})"
    when "Invoice" then "r.status IN (#{list(Invoice::UNPAID_STATUSES)})"
    when "ServiceRequest" then "r.status IN (#{list(ServiceRequest::OPEN_STATUSES)})"
    else raise ArgumentError, "No open-work rule for #{type}"
    end
  end

  # Every counted attachment in the business: its file, when it was attached, and whether its
  # record could lose it (ok).
  def self.holdings_sql(business_id, before:)
    StorageUsage::COUNTED.map do |type, (table, names)|
      ok = if StorageUsage::KEPT.include?(type) then "FALSE"
      else "NOT (#{open_work_sql(type)})#{" AND a.created_at < #{connection.quote(before.utc)}" if before}"
      end
      "SELECT a.id, a.blob_id, a.created_at, (#{ok}) AS ok FROM active_storage_attachments a JOIN #{table} r ON r.id = a.record_id " \
        "WHERE a.record_type = #{connection.quote(type)} AND a.name IN (#{list(names)}) AND r.business_id = #{Integer(business_id)}"
    end.join(" UNION ALL ")
  end

  # Files every holding of which may go: blob id, bytes (with resized copies) and the newest
  # holding's time; only `blob_ids` when given.
  def self.files_sql(business_id, before:, blob_ids: nil)
    only = blob_ids && "AND blob_id IN (#{blob_ids.map { Integer(_1) }.join(", ").presence || "NULL"})"
    <<~SQL
      WITH h AS (#{holdings_sql(business_id, before:)}),
      f AS (SELECT blob_id, MAX(created_at) AS newest FROM h GROUP BY blob_id HAVING bool_and(ok) #{only})
      SELECT f.blob_id, b.byte_size + COALESCE((
        SELECT SUM(vb.byte_size) FROM active_storage_variant_records vr
          JOIN active_storage_attachments va ON va.record_type = #{connection.quote(StorageUsage::VARIANT)} AND va.record_id = vr.id
          JOIN active_storage_blobs vb ON vb.id = va.blob_id
        WHERE vr.blob_id = f.blob_id), 0) AS bytes, f.newest
      FROM f JOIN active_storage_blobs b ON b.id = f.blob_id
    SQL
  end

  # Oldest first.
  def self.ordered_sql(business_id, before:, blob_ids: nil) = "SELECT blob_id, bytes FROM (#{files_sql(business_id, before:, blob_ids:)}) x ORDER BY newest, blob_id"

  # The oldest files until they add up to `target` bytes (the one that reaches it included),
  # worked out in the database however many files the business has.
  def self.tenth_sql(business_id, target)
    <<~SQL
      SELECT blob_id, bytes FROM (
        SELECT blob_id, bytes, newest, SUM(bytes) OVER (ORDER BY newest, blob_id) AS running FROM (#{files_sql(business_id, before: nil)}) x
      ) y WHERE running - bytes < #{Integer(target)} ORDER BY newest, blob_id
    SQL
  end

  def self.holding_ids_sql(business_id, blob_ids) = "SELECT id FROM (#{holdings_sql(business_id, before: nil)}) h WHERE blob_id IN (#{blob_ids.map { Integer(_1) }.join(", ")})"

  def self.batch(rows)
    return EMPTY if rows.empty?

    Batch.new(blob_ids: rows.map { _1.first.to_i }, files: rows.size, bytes: rows.sum { _1.last.to_i })
  end

  def self.deletable(business, before: nil, blob_ids: nil) = batch(connection.select_rows(ordered_sql(business.id, before:, blob_ids:)))

  # What a policy of `days` would delete today.
  def self.preview(business, days:) = deletable(business, before: days.to_i.days.ago)

  # "Clean up the oldest 10%": the oldest deletable files until they add up to a tenth of the
  # space used (by size, not by count).
  def self.oldest_tenth(business)
    target = Entitlements.for(business).used(:storage_bytes) * CLEANUP_SHARE / 100
    target.positive? ? batch(connection.select_rows(tenth_sql(business.id, target))) : EMPTY
  end

  # The confirm page's files, signed for this business, so the clean-up deletes those it showed.
  def self.sign(business, blob_ids) = verifier.generate(blob_ids, purpose: "cleanup-#{business.id}", expires_in: 1.hour)
  def self.verified(business, token) = verifier.verified(token.to_s, purpose: "cleanup-#{business.id}")
  def self.verifier = Rails.application.message_verifier("storage_cleanup")

  # Owners and Admins choose the policy. A longer one (or the same) applies now and drops a
  # shorter one waiting; a shorter one starts at the beginning of the business's day WAIT from now
  # (the daily run's first pass after that falls on that day, in any time zone), and Owners are
  # emailed. Returns :now, :waiting or :unchanged.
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
        starts_at = (business.today + WAIT.in_days.to_i).in_time_zone(business.time_zone)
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
    batch = preview(business, days:)
    delete!(business, batch.blob_ids, kind: "retention", days:) unless batch.empty?
  end

  # Deletes these files from every record of the business holding them, each checked again first
  # (one held by open work since is kept). In slices, each its own transaction; whatever was
  # deleted is logged even if a later slice fails (the error is then raised). Stored copies follow
  # 30 days later (ADR 0033). Returns the StorageCleanup, or nil when nothing could go.
  def self.delete!(business, blob_ids, kind:, by: nil, days: nil, slice: SLICE)
    files = bytes = 0
    cleanup = nil
    failed = true
    Tenancy.with_business(business) do
      blob_ids.each_slice(slice) do |ids_now|
        now = deletable(business, before: days&.days&.ago, blob_ids: ids_now)
        next if now.empty?

        ids = connection.select_values(holding_ids_sql(business.id, now.blob_ids))
        ActiveRecord::Base.transaction do
          StorageUsage.batched { ActiveStorage::Attachment.where(id: ids).includes(:record).find_each(&:purge_later) }
        end
        files += now.files
        bytes += now.bytes
      end
      failed = false
    ensure
      if files.positive?
        StoragePurge.log("#{kind} for business #{business.id}: #{files} files (#{StorageUsage.size(bytes)})#{" before a failure" if failed}")
        cleanup = StorageCleanup.create!(kind:, files_count: files, bytes:, retention_days: days, user: by)
      end
      StorageUsage.refresh_quietly(business.id)
    end
    cleanup
  end
end
