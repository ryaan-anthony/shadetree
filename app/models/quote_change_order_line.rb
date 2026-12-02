# QTE-10: one line of a change order: an existing quote line as it would be (keyed by the quote
# line's key, quote_line_item_id set), or a line to add (none; for overrun work, the on-site job
# line it covers). Priced like a quote line (DocumentLine).
class QuoteChangeOrderLine < ApplicationRecord
  include BusinessOwned
  include DocumentLine

  belongs_to :change_order, class_name: "QuoteChangeOrder", inverse_of: :line_items
  belongs_to :quote_line_item, optional: true # set by the change order, never by the form
  belongs_to :job_line_item, optional: true
  belongs_to :catalog_item, optional: true # set only through catalog_item_id_for, within the business

  before_validation { self.business ||= change_order&.business }
  validates :key, presence: true, length: { maximum: 64 }

  # What a new line copies from a quote line, and what an existing one keeps from it whatever the
  # builder sends (a change is to quantities, prices and discounts; the name is what was approved).
  COPIED = %w[key position name description quantity unit unit_price_cents taxable discount_kind discount_percent discount_amount_cents catalog_item_id].freeze
  KEPT = %w[name description unit taxable catalog_item_id].freeze

  def document_currency = change_order.currency
  def added? = quote_line_item_id.nil?
end
