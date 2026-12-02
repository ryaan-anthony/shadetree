# PAY-08: what an invoice takes off for money billed earlier. Progress billed on a line before it
# was done is credited on that line's final bill ("Billed earlier on INV-0003"), and progress left
# over on work with nothing left to bill (over-billing) on the quote's next invoice. Both come off
# before tax, at the tax rates the progress was charged at, so tax is charged once: the invoice
# prices them as negative lines.
#
# PAY-07: deposits and take-backs come after tax. A deposit credit takes what's been paid of a
# deposit invoice off a work invoice ("Deposit applied −$300.00"); a take-back adds back what a
# refund left over-applied ("Deposit refunded +$100.00"). Both point at the deposit invoice.
#
# Written under PAY-06's lock (the quote, then the invoice) and worked out again on a draft each
# time it's saved, so a draft is right when it's sent; a sent invoice's credits don't change.
class InvoiceCredit < ApplicationRecord
  include BusinessOwned

  KINDS = %w[progress over_billed deposit take_back].freeze
  PRE_TAX = %w[progress over_billed].freeze
  AFTER_TAX = %w[deposit take_back].freeze

  belongs_to :invoice, inverse_of: :credits
  belongs_to :source_invoice, class_name: "Invoice"
  belongs_to :source_line_item, class_name: "InvoiceLineItem", optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :amount_cents, numericality: { greater_than: 0, only_integer: true }

  before_validation { self.business ||= invoice&.business }

  # Credits that count: on an invoice that went out and isn't void. A draft's are worked out again
  # when it's sent.
  scope :counted, -> { joins(:invoice).where.not(invoices: { sent_at: nil }).where.not(invoices: { status: "void" }) }

  def pre_tax? = PRE_TAX.include?(kind)
  def after_tax? = AFTER_TAX.include?(kind)
  def take_back? = kind == "take_back"

  # PAY-07: what it does to the total due, in cents: a deposit applied takes off, a take-back adds.
  def signed_cents = kind == "take_back" ? amount_cents : -amount_cents
  def signed_amount = Money.new(signed_cents, invoice.currency)

  def amount = Money.new(amount_cents, invoice.currency)

  def tax_rate_list = tax_rates.map { Pricing::TaxRate.new(name: _1["name"], percent: _1["percent"]) }

  # A negative line carrying the tax the credited invoice charged on it (B14): that comes off each
  # rate's tax as it was charged, so "Credit from INV-x" is exactly what INV-x charged.
  def to_pricing = Pricing::Line.new(quantity: 1, unit_price: Money.new(-amount_cents, invoice.currency), tax_rates: tax_rate_list, credit: true, fixed_tax:)

  # { rate => Money } from tax_charged.
  def fixed_tax = tax_rate_list.to_h { |rate| [ rate, Money.new(tax_charged.find { _1["name"] == rate.name && _1["percent"].to_d == rate.percent.to_d }&.dig("cents").to_i, invoice.currency) ] }

  # The tax it carries, in cents.
  def tax_cents = tax_charged.sum { _1["cents"].to_i }

  LABELS = { "progress" => "Billed earlier on", "over_billed" => "Over-billed on", "deposit" => "Deposit applied from", "take_back" => "Deposit refunded on" }.freeze

  def label = "#{LABELS.fetch(kind)} #{source_invoice.number}"

  # What a revision keeps, so a discarded revision puts the same credits back.
  def snapshot = attributes.slice(*%w[kind source_invoice_id source_line_item_id amount_cents tax_rates tax_charged position])
end
