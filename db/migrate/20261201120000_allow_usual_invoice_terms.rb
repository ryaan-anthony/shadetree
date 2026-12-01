# #509: a business's usual days to pay are a choice of their own ("net_14"), up to 365 days.
# Rolling the app back past this needs `bin/rails invoices:usual_terms_to_custom` first (see
# docs/runbooks/operations.md); `down` does the same.
class AllowUsualInvoiceTerms < ActiveRecord::Migration[8.1]
  LISTED = "('due_on_receipt', 'net_7', 'net_15', 'net_30', 'custom')".freeze

  def up
    execute "SET LOCAL lock_timeout = '5s'"
    remove_check_constraint :invoices, name: "invoices_payment_terms"
    add_check_constraint :invoices, "payment_terms IN ('due_on_receipt', 'custom') OR (payment_terms ~ '^net_[1-9][0-9]{0,2}$' AND substring(payment_terms from 5)::int <= 365)",
                         name: "invoices_payment_terms", validate: false
    validate_check_constraint :invoices, name: "invoices_payment_terms"
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    execute "UPDATE invoices SET payment_terms = 'custom' WHERE payment_terms NOT IN #{LISTED}"
    execute "UPDATE invoice_revisions SET snapshot = jsonb_set(snapshot, '{payment_terms}', '\"custom\"') " \
            "WHERE snapshot ? 'payment_terms' AND snapshot->>'payment_terms' NOT IN #{LISTED}"
    remove_check_constraint :invoices, name: "invoices_payment_terms"
    add_check_constraint :invoices, "payment_terms IN #{LISTED}", name: "invoices_payment_terms"
  end
end
