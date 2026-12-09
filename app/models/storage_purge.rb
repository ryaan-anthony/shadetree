# ADR 0033: when a stored file leaves the bucket. Files live in Cloudflare R2, which keeps no old
# versions, and backups hold only the database, so a file someone deletes (a photo, an attachment,
# a replaced logo or profile photo, a deleted record's files) is let go of at once (its attachment
# goes and nobody sees it any more) but its stored copy is purged DELAY later
# (StoredFilePurge, PurgeStoredFilesJob). Until then a mistaken deletion or a bad release can be
# undone by attaching the file again (docs/runbooks/operations.md, "Getting a deleted file back").
#
# Purged as soon as they're let go of, through StoragePurgeJob:
# - a client's erasure and a business's deletion: personal data must actually go when asked
#   (ClientErasure, BusinessDeletion);
# - files with their own schedule: raw support email (14 days, OPS-05), data export archives
#   (when they expire, INS-02), client import files (7 days after the import, CLI-06);
# - generated PDFs, which are made again when needed (HasPdf), and resized copies of a file
#   that's being purged.
# Every purge is logged ("[storage] purged file …"), without file names.
#
# Active Storage's own calls end here: Attachment#purge_later and the purge of a file a deleted
# record held call Blob#purge_later, which StoragePurge::BlobHooks replaces
# (config/initializers/active_storage.rb). Attachment#purge and Blob#purge still purge at once.
module StoragePurge
  DELAY = 30.days
  # Attachments whose files go at once, with the reason logged.
  IMMEDIATE = {
    "ActionMailbox::InboundEmail" => "support email incinerated",
    "DataExport" => "data export expired",
    "ClientImport" => "client import file done with",
    "ActiveStorage::VariantRecord" => "resized copy of a purged file",
    "ActiveStorage::Blob" => "preview of a purged file"
  }.freeze
  STATE = :storage_purge
  # Key prefixes in the bucket for files with their own schedule, so a lifecycle rule there
  # (infra/r2.tf) removes any the app missed: a safety net, set well after the app's own deletion.
  PREFIXES = { exports: "exports", imports: "imports", inbound_emails: "inbound-emails" }.freeze

  # A new file's key under one of PREFIXES.
  def self.key(prefix) = "#{PREFIXES.fetch(prefix)}/#{ActiveStorage::Blob.generate_unique_secure_token(length: ActiveStorage::Blob::MINIMUM_TOKEN_LENGTH)}"

  # Within the block, files let go of are purged now instead of after DELAY.
  def self.immediately(reason:, &) = with(immediate: reason, &)

  def self.context = ActiveSupport::IsolatedExecutionState[STATE] || {}

  def self.with(**context)
    previous = ActiveSupport::IsolatedExecutionState[STATE]
    ActiveSupport::IsolatedExecutionState[STATE] = (previous || {}).merge(context.compact)
    yield
  ensure
    ActiveSupport::IsolatedExecutionState[STATE] = previous
  end

  # Blob#purge_later: now (in the background) or after DELAY.
  def self.later(blob)
    return unless blob.persisted?

    if (reason = context[:immediate])
      # Due at once too, so the daily run tries again if this purge fails (R2 down, say).
      StoredFilePurge.schedule(blob, purge_at: Time.current)
      StoragePurgeJob.perform_later(blob, reason)
    else
      StoredFilePurge.schedule(blob, business_id: context[:business_id] || Current.business&.id, client_id: context[:client_id],
                                     record: context[:record])
    end
  end

  # An attachment being let go of (Attachment#purge_later, or its record deleted): which business,
  # client and record it was on, and whether its file goes now.
  def self.letting_go(attachment, &)
    record = record_of(attachment)
    business_id = record.is_a?(Business) ? record.id : record.try(:business_id)
    client_id = record.try(:client_id) || record.try(:job).try(:client_id) # a visit's client is its job's
    with(immediate: IMMEDIATE[attachment.record_type], business_id:, client_id:, record: [ attachment.record_type, attachment.record_id ], &)
  end

  # The record, if it can be read here (outside a business, a business-owned one can't).
  def self.record_of(attachment)
    attachment.record
  rescue Tenancy::NoBusinessError
    nil
  end

  # A file that's been deleted (waiting to be purged, attached nowhere) isn't served, even to
  # someone holding an old link to it. Attaching it again serves it again.
  def self.withheld?(blob) = blob.present? && StoredFilePurge.exists?(blob_id: blob.id) && !blob.attachments.exists?

  # Purges the file and its resized copies now, unless something holds it again. Returns whether
  # it was purged.
  def self.purge!(blob, reason:)
    if blob.attachments.exists?
      StoredFilePurge.where(blob_id: blob.id).delete_all
      log("kept file #{blob.id}: it's in use again (#{reason})")
      return false
    end

    ActiveStorage::VariantRecord.where(blob_id: blob.id).find_each do |variant|
      variant.image.purge if variant.image.attached?
      variant.delete
    end
    blob.purge # quietly keeps a file something was attached to meanwhile
    if blob.destroyed?
      log("purged file #{blob.id} (#{ActiveSupport::NumberHelper.number_to_human_size(blob.byte_size)}): #{reason}")
    else
      log("kept file #{blob.id}: something still refers to it (#{reason})")
    end
    blob.destroyed?
  end

  def self.log(line) = Rails.logger.info("[storage] #{line}")

  module BlobHooks
    def purge_later = StoragePurge.later(self)
  end

  module AttachmentHooks
    def purge_later = StoragePurge.letting_go(self) { super }

    private

    def purge_dependent_blob = StoragePurge.letting_go(self) { super }
  end
end
