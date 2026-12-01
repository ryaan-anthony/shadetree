# #493: a catalog price may be as large as a quote or invoice line's (DocumentLine::MAX_UNIT_PRICE_CENTS),
# which doesn't fit a 32-bit column.
class ChangeCatalogItemPriceToBigint < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'" # the rewrite takes an exclusive lock: give up rather than queue behind traffic
    change_column :catalog_items, :unit_price_cents, :bigint
  end

  # Prices past the 32-bit limit may exist by then and wouldn't fit back.
  def down = raise ActiveRecord::IrreversibleMigration
end
