# PAY-09: refunds and what a person decided each was for. The invoice keeps the sums its balance,
# lists and badges need (Invoice#apply_payments!). Refunds from before this stay as they were:
# counted on their payment, with nothing to decide.
class CreateRefunds < ActiveRecord::Migration[8.1]
  def up
    create_table :refunds do |t|
      t.references :business, null: false, foreign_key: true
      t.string :uid, null: false
      t.references :invoice, null: false, foreign_key: true
      t.references :payment, null: false, foreign_key: true
      t.string :source, null: false
      t.bigint :amount_cents, null: false
      t.bigint :settled_cents, null: false, default: 0
      t.string :currency, null: false
      t.date :refunded_on, null: false
      t.string :reason
      t.string :provider_refund_id
      t.references :recorded_by, foreign_key: { to_table: :users }
      t.datetime :failed_at
      t.string :failure_reason
      t.timestamps
      t.index %i[business_id uid], unique: true
      t.index %i[business_id provider_refund_id], unique: true, where: "provider_refund_id IS NOT NULL"
      t.check_constraint "amount_cents > 0", name: "refunds_amount_positive"
      t.check_constraint "settled_cents >= 0 AND settled_cents <= amount_cents", name: "refunds_settled_within_amount"
      t.check_constraint "source IN ('recorded', 'online')", name: "refunds_source"
    end

    create_table :refund_decisions do |t|
      t.references :business, null: false, foreign_key: true
      t.string :uid, null: false
      t.references :refund, null: false, foreign_key: true
      t.string :kind, null: false
      t.bigint :amount_cents, null: false
      t.string :note
      t.references :decided_by, foreign_key: { to_table: :users }
      t.datetime :reversed_at
      t.references :reversed_by, foreign_key: { to_table: :users }
      t.string :reversal_reason
      t.timestamps
      t.index %i[business_id uid], unique: true
      t.check_constraint "amount_cents > 0", name: "refund_decisions_amount_positive"
      t.check_constraint "kind IN ('owed_back', 'still_owed', 'dispute')", name: "refund_decisions_kind"
    end

    add_column :invoices, :amount_refunded_cents, :bigint, null: false, default: 0
    add_column :invoices, :refund_credit_cents, :bigint, null: false, default: 0
    add_column :invoices, :refund_review_cents, :bigint, null: false, default: 0
    add_column :invoices, :reminder_round, :integer, null: false, default: 0
    add_column :payments, :refunds_reported_at, :datetime
    execute <<~SQL.squish
      UPDATE invoices SET amount_refunded_cents = refunds.cents
      FROM (SELECT invoice_id, SUM(refunded_cents) AS cents FROM payments WHERE refunded_cents > 0 GROUP BY invoice_id) refunds
      WHERE refunds.invoice_id = invoices.id
    SQL

    # Reminders start again for money due again: one run per rule, record and round.
    add_column :automation_runs, :round, :integer, null: false, default: 0
    add_column :automation_deliveries, :round, :integer, null: false, default: 0
    add_index :automation_runs, %i[rule_id subject_type subject_id round], unique: true, name: "index_automation_runs_once_per_round"
    add_index :automation_deliveries, %i[message_template_id subject_type subject_id round], unique: true, name: "index_automation_deliveries_once_per_round"
    remove_index :automation_runs, name: "index_automation_runs_once_per_subject"
    remove_index :automation_deliveries, name: "index_automation_deliveries_once"
  end

  def down
    add_index :automation_runs, %i[rule_id subject_type subject_id], unique: true, name: "index_automation_runs_once_per_subject"
    add_index :automation_deliveries, %i[message_template_id subject_type subject_id], unique: true, name: "index_automation_deliveries_once"
    remove_index :automation_runs, name: "index_automation_runs_once_per_round"
    remove_index :automation_deliveries, name: "index_automation_deliveries_once_per_round"
    remove_column :automation_runs, :round
    remove_column :automation_deliveries, :round
    remove_column :payments, :refunds_reported_at
    remove_columns :invoices, :amount_refunded_cents, :refund_credit_cents, :refund_review_cents, :reminder_round
    drop_table :refund_decisions
    drop_table :refunds
  end
end
