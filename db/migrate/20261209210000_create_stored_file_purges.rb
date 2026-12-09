# ADR 0033: a deleted file is let go of at once (its attachment goes) but its stored copy waits
# here 30 days before it is purged from the bucket, so a mistaken deletion or a bad release can
# be undone. The business, client and record it was detached from let a business deletion or a
# client's erasure purge it at once instead. A business deletion keeps its rows (business cleared,
# due now) so a purge that fails is tried again by the daily run.
class CreateStoredFilePurges < ActiveRecord::Migration[8.1]
  def change
    create_table :stored_file_purges do |t|
      t.references :blob, null: false, index: { unique: true }, foreign_key: { to_table: :active_storage_blobs, on_delete: :cascade }
      t.references :business, foreign_key: { on_delete: :nullify }
      t.references :client, foreign_key: { on_delete: :nullify }
      t.string :record_type
      t.bigint :record_id
      t.datetime :purge_at, null: false, index: true
      t.timestamps
      t.index %i[record_type record_id]
    end
  end
end
