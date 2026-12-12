# #645: a progress invoice billed before any work was done is a deposit to the client (PAY-07,
# PAY-08), so it's labelled one. Set when it's made; existing ones stay as they are.
class AddUpfrontToInvoices < ActiveRecord::Migration[8.1]
  def change
    add_column :invoices, :upfront, :boolean, default: false, null: false
  end
end
