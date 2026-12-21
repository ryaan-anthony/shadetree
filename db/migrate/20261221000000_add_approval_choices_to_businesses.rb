# QTE-11 (owner, 2026-12-19): Mark approved's one-tap notes, edited in Settings → Workflow. A
# business starts with "By phone", "In person" and "By email".
class AddApprovalChoicesToBusinesses < ActiveRecord::Migration[8.1]
  def change
    add_column :businesses, :approval_choices, :jsonb, default: [ "By phone", "In person", "By email" ], null: false
  end
end
