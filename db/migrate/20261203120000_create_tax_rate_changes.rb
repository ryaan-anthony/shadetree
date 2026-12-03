# #586: a tax rate's percent can be edited (CAT-04); each change is kept, with who made it and
# when, so the rate's page shows "Changed from 1% to 1.5% on Dec 2". The rate keeps its record:
# "Apply to new quotes and invoices" and locations' rates still point at it. Documents aren't
# affected: they copy the name and percent.
class CreateTaxRateChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :tax_rate_changes do |t|
      t.references :business, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :tax_rate, null: false, foreign_key: { on_delete: :cascade }
      t.references :changed_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.decimal :from_percent, precision: 7, scale: 4, null: false
      t.decimal :to_percent, precision: 7, scale: 4, null: false
      t.datetime :created_at, null: false
      t.index :business_id
    end
  end
end
