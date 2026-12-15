# Your data checks whether each table has any of the business's rows (DataExport.tables_with_rows);
# these three had no index starting with business_id, so an empty one meant reading the whole table.
class AddBusinessIndexesToNotesAndJobLines < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :job_line_items, :business_id, algorithm: :concurrently, if_not_exists: true
    add_index :service_request_notes, :business_id, algorithm: :concurrently, if_not_exists: true
    add_index :visit_notes, :business_id, algorithm: :concurrently, if_not_exists: true
  end
end
