# #621: the business's workflow. Requests and Quotes can each be switched off; Jobs and
# Invoices are always on. Both on by default, as every business works today.
class AddWorkflowToBusinesses < ActiveRecord::Migration[8.1]
  def change
    add_column :businesses, :requests_enabled, :boolean, default: true, null: false
    add_column :businesses, :quotes_enabled, :boolean, default: true, null: false
  end
end
