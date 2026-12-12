# #625: each deletion of a business's photos and attachments, for the Storage page and the ops
# console: the daily retention run ("Deleted 214 photos older than 1 year, 2.3 GB") and "Clean up
# the oldest 10%" (who asked).
class CreateStorageCleanups < ActiveRecord::Migration[8.1]
  def change
    create_table :storage_cleanups do |t|
      t.references :business, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :uid, null: false
      t.string :kind, null: false
      t.integer :files_count, null: false, default: 0
      t.bigint :bytes, null: false, default: 0
      t.integer :retention_days
      t.references :user, foreign_key: { on_delete: :nullify }
      t.datetime :created_at, null: false
      t.index %i[business_id created_at]
      t.index :uid, unique: true
      t.check_constraint "kind IN ('retention', 'cleanup')", name: "storage_cleanups_kind"
    end
  end
end
