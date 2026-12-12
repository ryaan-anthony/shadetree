# #656: the email a client's invoices and receipts go to, when they have several.
class AddSendInvoicesToClientContactMethods < ActiveRecord::Migration[8.1]
  def change
    add_column :client_contact_methods, :send_invoices, :boolean, default: false, null: false
  end
end
