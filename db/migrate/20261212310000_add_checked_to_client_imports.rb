# #657: the whole file checked at the chosen columns, before importing: what importing would do
# (added, skipped, can't be added) and the rows worth a look, for the preview's Problems tab.
class AddCheckedToClientImports < ActiveRecord::Migration[8.1]
  def change
    add_column :client_imports, :checked, :jsonb, default: {}, null: false
  end
end
