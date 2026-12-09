# ADR 0033: staging's records from before the move to Cloudflare R2 name files that stayed on the
# old disk volume, so their pages would show broken images. This forgets them: each stored file
# the database names that isn't in the app's storage is removed from the database (its
# attachments, resized copies and blob row; a stored PDF is just made again). Nothing is deleted
# from storage. Staging (and development) only: production never had files on disk.
#
#   bin/rails storage:forget_missing_files          # lists what it would forget
#   bin/rails storage:forget_missing_files APPLY=1  # forgets it
class MissingStoredFiles
  class NotAllowed < StandardError; end

  def self.allowed?(env = ENV) = Rails.env.local? || env["APP_ENVIRONMENT"] == "staging"

  def initialize(service: ActiveStorage::Blob.service)
    @service = service
  end

  # The blobs whose file isn't in the app's storage (or that name another storage service).
  def blobs
    ActiveStorage::Blob.find_each.reject { _1.service_name == @service.name.to_s && @service.exist?(_1.key) }
  end

  # Forgets the given blobs; returns how many attachments went with them.
  def forget!(blobs, env: ENV)
    raise NotAllowed, "only on staging (APP_ENVIRONMENT=staging) or in development" unless self.class.allowed?(env)

    blobs.sum do |blob|
      ActiveStorage::Blob.transaction do
        variant_ids = ActiveStorage::VariantRecord.where(blob_id: blob.id).ids
        detached = ActiveStorage::Attachment.where(blob_id: blob.id).delete_all
        ActiveStorage::Attachment.where(record_type: "ActiveStorage::VariantRecord", record_id: variant_ids).delete_all
        ActiveStorage::Attachment.where(record_type: "ActiveStorage::Blob", record_id: blob.id).delete_all
        ActiveStorage::VariantRecord.where(id: variant_ids).delete_all
        ActiveStorage::Blob.where(id: blob.id).delete_all # stored PDFs' columns are cleared by their foreign keys
        detached
      end
    end
  end
end
