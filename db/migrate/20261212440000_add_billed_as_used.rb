# #642 (owner, D2): a service "Billed as used" (chemicals, parts) is priced each on the quote and
# billed for what's used, without a change order. The quote's line keeps the flag as it was when
# added, as documents copy their values (CAT-03).
class AddBilledAsUsed < ActiveRecord::Migration[8.1]
  def change
    add_column :catalog_items, :billed_as_used, :boolean, default: false, null: false
    add_column :quote_line_items, :billed_as_used, :boolean, default: false, null: false
  end
end
