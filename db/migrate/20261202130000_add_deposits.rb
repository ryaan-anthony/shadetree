# PAY-07: deposits.
#
# - invoices.kind gains "deposit" (money taken up front against an approved quote, one untaxed
#   line) and "take_back" (a deposit refunded after it was applied, billed back when no work
#   invoice is left to take it). A take-back invoice names its deposit (deposit_invoice_id).
# - invoice_credits.kind gains "deposit" (what's been paid of a deposit, taken off a work invoice
#   after tax) and "take_back" (a refunded deposit's over-applied money added back, after tax).
# - What covers a deposit beyond its payments (Invoice#covered_cents): deposit_refunded_applied_cents,
#   money refunded (or lost in a dispute) after it came off work invoices, which take-backs bring
#   back instead; deposit_released_cents, what it no longer asks for (Stop asking for the rest, or
#   such a refund whose work invoice was then voided).
class AddDeposits < ActiveRecord::Migration[8.1]
  def up
    remove_check_constraint :invoices, name: "invoices_kind"
    add_check_constraint :invoices, "kind IN ('work', 'progress', 'deposit', 'take_back')", name: "invoices_kind"
    remove_check_constraint :invoice_credits, name: "invoice_credits_kind"
    add_check_constraint :invoice_credits, "kind IN ('progress', 'over_billed', 'deposit', 'take_back')", name: "invoice_credits_kind"
    add_reference :invoices, :deposit_invoice, foreign_key: { to_table: :invoices }, index: true
    add_column :invoices, :deposit_refunded_applied_cents, :bigint, default: 0, null: false
    add_column :invoices, :deposit_released_cents, :bigint, default: 0, null: false
  end

  def down
    remove_column :invoices, :deposit_released_cents
    remove_column :invoices, :deposit_refunded_applied_cents
    remove_reference :invoices, :deposit_invoice, foreign_key: { to_table: :invoices }, index: true
    remove_check_constraint :invoice_credits, name: "invoice_credits_kind"
    add_check_constraint :invoice_credits, "kind IN ('progress', 'over_billed')", name: "invoice_credits_kind"
    remove_check_constraint :invoices, name: "invoices_kind"
    add_check_constraint :invoices, "kind IN ('work', 'progress')", name: "invoices_kind"
  end
end
