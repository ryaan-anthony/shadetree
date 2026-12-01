# #509: a business's usual days to pay are a choice of their own ("net_14"), up to 365 days.
class AllowUsualInvoiceTerms < ActiveRecord::Migration[8.1]
  def up
    remove_check_constraint :invoices, name: "invoices_payment_terms"
    add_check_constraint :invoices, "payment_terms IN ('due_on_receipt', 'custom') OR payment_terms ~ '^net_[1-9][0-9]{0,2}$'", name: "invoices_payment_terms"
  end

  def down
    execute "UPDATE invoices SET payment_terms = 'custom' WHERE payment_terms NOT IN ('due_on_receipt', 'net_7', 'net_15', 'net_30', 'custom')"
    remove_check_constraint :invoices, name: "invoices_payment_terms"
    add_check_constraint :invoices, "payment_terms IN ('due_on_receipt', 'net_7', 'net_15', 'net_30', 'custom')", name: "invoices_payment_terms"
  end
end
