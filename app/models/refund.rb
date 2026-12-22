# PAY-09: money given back on a payment, as its own entry: the payment keeps its amount, and its
# refunded_cents is the sum of these (and of refunds from before them). Staff record one on a
# payment they recorded; the provider reports those on card payments. It never changes what's due by
# itself: a person decides what it was for (RefundDecision). One that failed, or never happened,
# stays on the list and counts for nothing.
#
# settled_cents: the part that left nothing more to pay when it came (an overpayment given back, or
# a deposit's money PAY-07 already bills back), so there's nothing to decide about it.
class Refund < ApplicationRecord
  include BusinessOwned
  include HasMoney

  SOURCES = %w[recorded online].freeze

  belongs_to_business_record :invoice
  belongs_to_business_record :payment
  belongs_to :recorded_by, class_name: "User", optional: true
  has_many :decisions, -> { order(:id) }, class_name: "RefundDecision", inverse_of: :refund, dependent: :delete_all

  money :amount, currency: -> { self.currency ||= payment&.currency }

  normalizes :reason, with: ->(value) { value.to_s.squish.presence }

  validates :source, inclusion: { in: SOURCES }
  validates :amount, presence: true
  validates :refunded_on, presence: true
  validates :reason, presence: { message: "Say why you gave it back." }, if: :recorded?
  validates :reason, length: { maximum: 200 }
  validate :amount_fits_the_payment, on: :create
  validate :refunded_on_is_plausible, if: :recorded?

  scope :live, -> { where(failed_at: nil) }

  def recorded? = source == "recorded"
  def online? = source == "online"
  def failed? = failed_at.present?
  def live_decisions = decisions.select(&:live?)
  def undecided_cents = failed? || recorded? ? 0 : [ amount_cents - settled_cents - live_decisions.sum(&:amount_cents), 0 ].max

  def summary = { "amount_cents" => amount_cents, "currency" => currency, "refunded_on" => refunded_on&.iso8601, "method" => payment.payment_method, "detail" => payment.method_detail }.compact

  private

  def amount_fits_the_payment
    return if amount_cents.nil? || payment.nil?
    return errors.add(:amount, "must be more than zero") unless amount_cents.positive?

    left = payment.refundable_cents
    errors.add(:amount, "is more than what's left of this payment (#{Money.new(left, currency).format})") if amount_cents > left
  end

  def refunded_on_is_plausible
    return unless refunded_on && payment

    errors.add(:refunded_on, "can't be in the future") if refunded_on > business.today
    errors.add(:refunded_on, "is before the payment (#{payment.received_on.to_fs(:long)})") if refunded_on < payment.received_on
  end
end
