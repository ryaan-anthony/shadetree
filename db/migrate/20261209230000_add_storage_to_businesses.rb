# #625: photos and attachments against the plan's storage_bytes limit. The use is kept here (the
# sum of the business's counted files, refreshed when one is attached or let go, and reconciled
# daily), with the retention policy: how many days photos and attachments are kept (30 days to 3
# years, 3 years by default). A shorter policy waits 7 days before its first deletion: the next
# policy and when it starts sit beside the one in force until then.
class AddStorageToBusinesses < ActiveRecord::Migration[8.1]
  def change
    change_table :businesses, bulk: true do |t|
      t.bigint :storage_bytes_used, default: 0, null: false
      t.datetime :storage_counted_at
      t.integer :file_retention_days, default: 1095, null: false
      t.integer :file_retention_next_days
      t.datetime :file_retention_next_at
    end
    add_check_constraint :businesses, "file_retention_days BETWEEN 30 AND 1095", name: "businesses_file_retention_days"
    add_check_constraint :businesses, "file_retention_next_days IS NULL OR file_retention_next_days BETWEEN 30 AND 1095",
                         name: "businesses_file_retention_next_days"
  end
end
