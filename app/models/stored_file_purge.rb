# ADR 0033: a file someone deleted, waiting StoragePurge::DELAY before PurgeStoredFilesJob
# removes it from the bucket. The business, client and record it was on let a business deletion
# or a client's erasure purge it at once instead. A purge done at once leaves a row due now too,
# so the daily run tries again if it failed.
#
# Not BusinessOwned (ADR 0014), though it has business_id: it's the platform's own queue of
# purges, read only by jobs that work across businesses (the daily run, business deletion) or
# that hold the business already (erasure), never shown to anyone or reached from a request.
# A business deletion keeps its rows (business cleared, due now) rather than deleting them.
class StoredFilePurge < ApplicationRecord
  belongs_to :blob, class_name: "ActiveStorage::Blob"

  scope :due, -> { where(purge_at: ..Time.current) }

  # record: [type, id] of the record the file was attached to, when known.
  def self.schedule(blob, business_id: nil, client_id: nil, record: nil, purge_at: StoragePurge::DELAY.from_now)
    upsert({ blob_id: blob.id, business_id:, client_id:, record_type: record&.first, record_id: record&.last, purge_at: },
           unique_by: :blob_id)
  end

  # These files, due now (a business deletion: the daily run is the safety net for its purge).
  def self.due_now(blob_ids)
    now = Time.current
    upsert_all(blob_ids.map { { blob_id: _1, purge_at: now } }, unique_by: :blob_id) if blob_ids.any?
  end

  # The files waiting here that were on these records, for purging now.
  def self.blob_ids_for(records_by_type)
    records_by_type.sum([]) { |type, ids| ids.empty? ? [] : where(record_type: type, record_id: ids).pluck(:blob_id) }
  end
end
