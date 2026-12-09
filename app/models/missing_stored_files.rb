# ADR 0033: staging's records from before the move to Cloudflare R2 name files that stayed on the
# old disk volume, so their pages would show broken images. This forgets them: each blob stored
# on another service than the app's own (the old disk service, "local") is removed from the
# database with its attachments and resized copies (a stored PDF is just made again). Nothing is
# deleted from storage. Staging (and development) only: production never had files on disk.
#
# It trusts nothing about the bucket: if any file stored since the move (on the app's own service)
# is missing from it, the settings point at the wrong bucket, and it refuses to forget anything.
#
#   bin/rails storage:forget_missing_files          # lists what it would forget
#   bin/rails storage:forget_missing_files APPLY=1  # forgets it
class MissingStoredFiles
  class NotAllowed < StandardError; end

  def self.allowed?(env = ENV) = Rails.env.local? || env["APP_ENVIRONMENT"] == "staging"

  def initialize(service: ActiveStorage::Blob.service)
    @service = service
  end

  # The blobs from before the move: stored on another service than the app's.
  def blobs = ActiveStorage::Blob.where.not(service_name: @service.name.to_s).to_a

  # Files stored since the move that the bucket doesn't have: any at all means a wrong bucket.
  def missing_since_the_move = ActiveStorage::Blob.where(service_name: @service.name.to_s).find_each.reject { @service.exist?(_1.key) }

  # Forgets the given blobs; returns how many of the app's records' attachments went with them.
  def forget!(blobs, env: ENV)
    raise NotAllowed, "only on staging (APP_ENVIRONMENT=staging) or in development" unless self.class.allowed?(env)
    if (missing = missing_since_the_move).any?
      raise NotAllowed, "#{missing.size} files stored since the move to R2 aren't in #{@service.name} storage: " \
                        "check R2_BUCKET and R2_ACCOUNT_ID before forgetting anything"
    end

    blobs.sum do |blob|
      ActiveStorage::Blob.transaction do
        variant_ids = ActiveStorage::VariantRecord.where(blob_id: blob.id).ids
        attachments = ActiveStorage::Attachment.where(blob_id: blob.id)
        detached = attachments.where.not(record_type: %w[ActiveStorage::VariantRecord ActiveStorage::Blob]).count # on the app's records
        attachments.delete_all
        ActiveStorage::Attachment.where(record_type: "ActiveStorage::VariantRecord", record_id: variant_ids).delete_all
        ActiveStorage::Attachment.where(record_type: "ActiveStorage::Blob", record_id: blob.id).delete_all
        ActiveStorage::VariantRecord.where(id: variant_ids).delete_all
        ActiveStorage::Blob.where(id: blob.id).delete_all # stored PDFs' columns are cleared by their foreign keys
        detached
      end
    end
  end
end
