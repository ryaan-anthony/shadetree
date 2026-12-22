# PAY-09: what a person decided a refund, or part of it, was for (owner, 2026-12-22). Never edited:
# a changed mind reverses it, with a reason, and makes another.
#
#   owed_back   the money was the client's: a credit on the invoice, off what's due and off what the
#               quote owes them
#   still_owed  they owe it again, by a new due date; the quote is unchanged
#   dispute     it's part of a card dispute: due again, like a lost one, and never chased
class RefundDecision < ApplicationRecord
  include BusinessOwned

  KINDS = { "owed_back" => "It was owed back", "still_owed" => "They still owe it", "dispute" => "It's part of a dispute" }.freeze

  belongs_to_business_record :refund
  belongs_to :decided_by, class_name: "User", optional: true
  belongs_to :reversed_by, class_name: "User", optional: true

  normalizes :note, :reversal_reason, with: ->(value) { value.to_s.squish.first(200).presence }

  validates :kind, inclusion: { in: KINDS.keys }
  validates :amount_cents, numericality: { greater_than: 0 }

  scope :live, -> { where(reversed_at: nil) }

  def live? = reversed_at.nil?
  def label = KINDS.fetch(kind)
  def amount = Money.new(amount_cents, refund.currency)
  def owed_back? = kind == "owed_back"
end
