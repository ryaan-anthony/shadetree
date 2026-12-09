# ADR 0033: a file someone deleted, waiting StoragePurge::DELAY before PurgeStoredFilesJob
# removes it from the bucket. The business and record it was on let a business deletion or a
# client's erasure purge it at once instead. Not shown to anyone; nothing here is business data
# beyond those ids.
class StoredFilePurge < ApplicationRecord
  belongs_to :blob, class_name: "ActiveStorage::Blob"

  scope :due, -> { where(purge_at: ..Time.current) }

  # record: [type, id] of the record the file was attached to, when known.
  def self.schedule(blob, business_id:, record: nil)
    upsert({ blob_id: blob.id, business_id:, record_type: record&.first, record_id: record&.last, purge_at: StoragePurge::DELAY.from_now },
           unique_by: :blob_id)
  end

  # The files waiting here that were on these records, for purging now.
  def self.blob_ids_for(records_by_type)
    records_by_type.sum([]) { |type, ids| ids.empty? ? [] : where(record_type: type, record_id: ids).pluck(:blob_id) }
  end
end
