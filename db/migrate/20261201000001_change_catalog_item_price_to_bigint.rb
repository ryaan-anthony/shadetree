# #493: a catalog price may be as large as a quote or invoice line's (DocumentLine::MAX_UNIT_PRICE_CENTS),
# which doesn't fit a 32-bit column.
class ChangeCatalogItemPriceToBigint < ActiveRecord::Migration[8.1]
  def up = change_column :catalog_items, :unit_price_cents, :bigint
  def down = change_column :catalog_items, :unit_price_cents, :integer
end
