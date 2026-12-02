# QTE-10: change orders.
#
# - quote_change_orders: a proposed change to an approved quote, its own row (an approved quote
#   allows one approval, and Quote#revise! edits in place). It's priced like a quote (its tax
#   rates, discount and the cached totals) from its lines, and keeps the quote as it stood when the
#   change was started (`before_snapshot`), so what changed and the old total can always be shown.
#   kind: "change" (staff's Change quote) or "work_done" (overrun work already done by `job`).
#   One draft or sent change order per quote at a time (the partial unique index).
# - quote_change_order_lines: the proposed lines, keyed by the quote line's key; an existing line
#   keeps its quote_line_item_id, an added one has none (work_done: the on-site job line it
#   covers, if any).
# - quote_responses.change_order_id: a change order's answer, recorded like the quote's (typed
#   name, terms, evidence, snapshot). The one-approval index is re-keyed to (quote, change order).
# - job_claims.kept_unit_price_cents / kept_discount_percent: the price completed and billed work
#   keeps when a change order changes its line's price (PAY-08's base and QTE-09's Approved).
# - job_claims.overrun_quantity: an overrun typed at completion, until the client answers.
# - businesses.staff_approve_change_orders: "Staff can mark a change approved for the client".
# - quotes.rest_of_quote_id: "Quote the rest" (a new draft for a shortfall), which a technician
#   who quotes their assigned requests may also open (QTE-07).
class CreateQuoteChangeOrders < ActiveRecord::Migration[8.1]
  def change
    create_table :quote_change_orders do |t|
      t.references :business, null: false, foreign_key: true
      t.string :uid, null: false
      t.references :quote, null: false, foreign_key: true
      t.integer :number, null: false
      t.string :kind, null: false, default: "change"
      t.string :status, null: false, default: "draft"
      t.references :job, foreign_key: true
      t.string :currency, null: false
      t.jsonb :tax_rates, null: false, default: []
      t.boolean :prices_include_tax, null: false, default: false
      t.string :discount_kind
      t.decimal :discount_percent, precision: 7, scale: 4
      t.bigint :discount_amount_cents
      t.bigint :subtotal_cents, null: false, default: 0
      t.bigint :discount_total_cents, null: false, default: 0
      t.bigint :tax_cents, null: false, default: 0
      t.bigint :total_cents, null: false, default: 0
      t.jsonb :before_snapshot, null: false, default: {}
      t.bigint :before_total_cents, null: false, default: 0
      t.bigint :after_total_cents # the new total as it applied (KeptPrices), for the history
      t.text :message
      t.date :expires_on
      t.datetime :sent_at
      t.references :sent_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :decided_at
      t.datetime :applied_at
      t.references :applied_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.integer :lock_version, null: false, default: 0
      t.timestamps
      t.index :uid, unique: true
      t.index %i[quote_id number], unique: true
      t.index :quote_id, unique: true, where: "status IN ('draft', 'sent')", name: "index_quote_change_orders_one_waiting"
      t.check_constraint "kind IN ('change', 'work_done')", name: "quote_change_orders_kind"
      t.check_constraint "status IN ('draft', 'sent', 'approved', 'declined', 'expired', 'withdrawn', 'applied')", name: "quote_change_orders_status"
      t.check_constraint "kind = 'change' OR job_id IS NOT NULL", name: "quote_change_orders_work_done_job"
      t.check_constraint "char_length(message) <= 5000", name: "quote_change_orders_message_length"
    end

    create_table :quote_change_order_lines do |t|
      t.references :business, null: false, foreign_key: true
      t.references :change_order, null: false, foreign_key: { to_table: :quote_change_orders, on_delete: :cascade }
      t.references :quote_line_item, foreign_key: true
      t.references :job_line_item, foreign_key: { on_delete: :nullify }
      t.references :catalog_item, foreign_key: true
      t.string :key, null: false
      t.integer :position, null: false, default: 0
      t.string :name, null: false, default: ""
      t.text :description
      t.decimal :quantity, precision: 12, scale: 4, null: false, default: 1
      t.string :unit
      t.bigint :unit_price_cents, null: false, default: 0
      t.boolean :taxable, null: false, default: true
      t.string :discount_kind
      t.decimal :discount_percent, precision: 7, scale: 4
      t.bigint :discount_amount_cents
      t.timestamps
      t.index %i[change_order_id key], unique: true
      t.check_constraint "quantity >= 0", name: "quote_change_order_lines_quantity_nonnegative"
      t.check_constraint "discount_kind IS NULL OR discount_kind IN ('percent', 'amount')", name: "quote_change_order_lines_discount_kind"
    end

    add_reference :quote_responses, :change_order, foreign_key: { to_table: :quote_change_orders }
    remove_index :quote_responses, :quote_id, unique: true, where: "kind = 'approved'", name: "index_quote_responses_one_approval"
    add_index :quote_responses, %i[quote_id change_order_id], unique: true, where: "kind = 'approved'", nulls_not_distinct: true,
                                                               name: "index_quote_responses_one_approval"
    add_index :quote_responses, :change_order_id, unique: true, where: "change_order_id IS NOT NULL", name: "index_quote_responses_one_per_change_order"

    add_column :job_claims, :kept_unit_price_cents, :bigint
    add_column :job_claims, :kept_discount_percent, :decimal, precision: 7, scale: 4
    # More done than the quote had, typed at completion and not yet in an approved change order: kept
    # so "Ask the client to approve" finds it even when another change order was waiting then.
    add_column :job_claims, :overrun_quantity, :decimal, precision: 12, scale: 4, default: 0, null: false
    # Owner, 2026-12-02: staff may record a change order's approval the client gave by phone.
    add_column :businesses, :staff_approve_change_orders, :boolean, default: false, null: false

    add_reference :quotes, :rest_of_quote, foreign_key: { to_table: :quotes, on_delete: :nullify }

    # The quote's history records change orders sent, applied and withdrawn.
    old_kinds = %w[archived unarchived expiry_extended duplicated revised repriced ready_for_review sent_without_review
                   series_started series_jobs_made series_missed series_schedule_emailed series_schedule_not_emailed occurrence_skipped series_stopped series_failed] # JOB-10 (20261203090000)
    new_kinds = old_kinds + %w[change_order_sent change_order_applied change_order_withdrawn]
    reversible do |dir|
      dir.up { replace_kinds(new_kinds) }
      dir.down { replace_kinds(old_kinds) }
    end
  end

  private

  def replace_kinds(kinds)
    remove_check_constraint :quote_events, name: "quote_events_kind"
    add_check_constraint :quote_events, "kind IN (#{kinds.map { "'#{_1}'" }.join(", ")})", name: "quote_events_kind"
  end
end
