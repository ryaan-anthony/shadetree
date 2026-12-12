# #656: a client's purchase order or reference number, on a quote and copied to its jobs and
# invoices.
class AddPoReferenceToDocuments < ActiveRecord::Migration[8.1]
  def change
    add_column :quotes, :po_reference, :string
    add_column :jobs, :po_reference, :string
    add_column :invoices, :po_reference, :string
  end
end
