# PAY-09: an invoice's refunds. One definition of what's due (Invoice#covered_cents, OWED_SQL):
#
#   due = total − credits for refunds that were owed back − (collected − refunded)
#
# less what's still under review: until a person decides what a provider's refund was for, nobody is
# asked for it. Kept on the invoice by apply_payments!, under its lock:
#
#   amount_refunded_cents  given back on its payments
#   refund_credit_cents    decided as owed back
#   refund_review_cents    waiting for a decision, never more than the refunds left unpaid
#
# Nothing here changes a quote. What it owes the client goes down only by those credits
# (BillingLedger#summary).
module InvoiceRefunds
  extend ActiveSupport::Concern

  # Staff see the message.
  class Refused < StandardError; end

  NOT_THROUGH = "The payment provider says it didn't go through.".freeze

  included do
    has_many :refunds, -> { order(:refunded_on, :id) }, inverse_of: :invoice, dependent: :restrict_with_exception
    scope :refunds_to_review, -> { where(refund_review_cents: 1..).where.not(status: "void") }
  end

  def refunds? = amount_refunded_cents.positive?
  def refund_review? = refund_review_cents.positive?
  def amount_refunded = Money.new(amount_refunded_cents, currency)
  def amount_collected = Money.new(amount_paid_cents + amount_refunded_cents, currency)
  def refund_credit = Money.new(refund_credit_cents, currency)
  def refund_review = Money.new(refund_review_cents, currency)

  # The badge beside the status: "refunded" (nothing kept), "partly_refunded" or nil.
  def refund_state
    return unless refunds?

    amount_paid_cents.positive? ? "partly_refunded" : "refunded"
  end

  def refunds_under_review = refund_review? ? refunds.includes(:payment, :decisions).select { _1.undecided_cents.positive? } : []

  # The most one refund's decision can be for.
  def review_room_cents(refund) = [ refund.undecided_cents, refund_review_cents ].min

  # Staff gave back some of a payment they recorded, and say what it was for. Returns the Refund;
  # with errors on it, nothing changed.
  def record_refund!(payment, kind:, by:, due_on: nil, **attributes)
    transaction do
      lock_for_refund!(payment)
      raise Refused, "Card refunds come from your payment provider: refund it there." if payment.online?

      refund = refunds.new(business:, payment:, currency:, source: "recorded", recorded_by: by, **attributes)
      return refund unless refund.valid?

      refund.errors.add(:base, "Say what the refund was for.") unless kind.in?(%w[owed_back still_owed])
      due_on = new_due_date(due_on) { refund.errors.add(:due_on, _1) } if kind == "still_owed"
      return refund if refund.errors.any?

      add_refund!(refund)
      record!(:refund_recorded, by:, refund: refund.uid, reason: refund.reason, **refund.summary)
      ClientEvent.record!(client, :payment_refunded, subject: self, by:, **refund.summary.except("detail"))
      to_decide = refund.amount_cents - refund.settled_cents
      to_decide.positive? ? decide!(refund, kind, to_decide, by:, due_on:) : apply_payments!(by:)
      refund
    end
  end

  # What a refund under review was for, or part of it.
  def decide_refund!(refund, kind:, by:, amount_cents: nil, note: nil, due_on: nil)
    transaction do
      lock_for_refund!(refund.payment)
      refund.lock!
      refund.decisions.reset
      room = review_room_cents(refund)
      raise Refused, "That refund has already been decided." unless room.positive?
      raise Refused, "Say what the refund was for." unless RefundDecision::KINDS.key?(kind)

      amount_cents ||= room
      raise Refused, "Decide from $0.01 to #{Money.new(room, currency).format} of it." unless amount_cents.between?(1, room)

      due_on = new_due_date(due_on) { raise Refused, "The new due date #{_1}." } if kind == "still_owed"
      decide!(refund, kind, amount_cents, by:, note:, due_on:)
    end
  end

  # A decision that was wrong: reversed with a reason, and another made for the same money.
  def change_refund_decision!(decision, kind:, reason:, by:, due_on: nil)
    transaction do
      refund = decision.refund
      lock_for_refund!(refund.payment)
      decision.lock!
      raise Refused, "That decision was already changed." unless decision.live? && !refund.failed?
      raise Refused, "Say why it's changing." if reason.to_s.squish.empty?
      raise Refused, "Choose something else it was for." unless RefundDecision::KINDS.key?(kind) && kind != decision.kind
      if kind == "owed_back" && balance.cents < decision.amount_cents
        raise Refused, "They've paid since, so #{decision.amount.format} isn't due on #{number} any more. If they paid it twice, refund the later payment."
      end

      due_on = new_due_date(due_on) { raise Refused, "The new due date #{_1}." } if kind == "still_owed"
      reverse!(decision, reason:, by:)
      decide!(refund, kind, decision.amount_cents, by:, note: reason, due_on:, was: decision.kind)
    end
  end

  # A recorded refund that didn't happen (typed by mistake, a check never cashed): it stays on the
  # list and counts for nothing.
  def cancel_refund!(refund, reason:, by:)
    transaction do
      lock_for_refund!(refund.payment)
      refund.lock!
      raise Refused, "Card refunds come from your payment provider, so they can't be cancelled here." if refund.online?
      raise Refused, "That refund was already cancelled." if refund.failed?
      raise Refused, "Say why it didn't happen." if reason.to_s.squish.empty?

      fail!(refund, reason: reason.to_s.squish.first(200), by:)
    end
  end

  # What the provider says now about every refund on a card payment (PaymentGateway#refunds), each
  # with its own id, so notices can come late, twice or out of order. A new one is for a person to
  # review; one that failed or was cancelled is marked, and never comes back. Those counted before
  # refunds were kept (PAY-04's total) are taken on as they were, with nothing to decide. Returns what
  # happened: any of :refunded, :failed.
  def sync_refunds!(payment, list)
    transaction do
      lock_with_quote!
      payment.lock!
      known = payment.refunds.where(source: "online").includes(:decisions).index_by(&:provider_refund_id)
      before = payment.refunded_cents - known.values.reject(&:failed?).sum(&:amount_cents)
      gone = ->(refund) { refund["status"].in?(%w[failed canceled]) }
      failed = list.select(&gone).filter_map { known[_1["id"]] }.reject(&:failed?)
      unknown = list.reject { known.key?(_1["id"]) }.sort_by { [ _1["created"].to_i, _1["id"] ] }
      # The oldest live ones are those counted before; one made since the payment last changed can't be.
      kept, fresh = unknown.reject(&gone).partition { |refund| before >= refund["amount"].to_i && refund["created"].to_i <= payment.updated_at.to_i && (before -= refund["amount"].to_i) }
      # One that failed before we heard of it is kept as failed, so an older copy can't bring it back.
      unknown.select(&gone).each { insert_refund!(reported_refund(payment, _1).tap { |refund| refund.assign_attributes(failed_at: Time.current, failure_reason: NOT_THROUGH) }) }
      changed = failed.any? || fresh.any? || before.positive?
      discard_revision!(by: nil) if revising? && changed
      kept.each { insert_refund!(reported_refund(payment, _1).tap { |refund| refund.settled_cents = refund.amount_cents }) }
      failed.each { fail!(_1, reason: NOT_THROUGH) }
      if before.positive? # counted before refunds were kept, and not live any more
        payment.update!(refunded_cents: payment.refunded_cents - before)
        apply_payments!
      end
      fresh.each do |reported|
        refund = add_refund!(reported_refund(payment, reported))
        record!(:payment_refunded, payment: payment.uid, refunded_cents: refund.amount_cents, **payment.summary)
        ClientEvent.record!(client, :payment_refunded, subject: self, **refund.summary.except("detail"))
        apply_payments!
      end
      [ (:refunded if fresh.any?), (:failed if failed.any? || before.positive?) ].compact
    end
  end

  private

  def lock_for_refund!(payment)
    lock_with_quote!
    payment.lock!
    raise Refused, "Invoice #{number} is void." if void?
    raise Refused, "Send or discard the changes to invoice #{number} first." if draft?
  end

  # The refund and its payment, and how much of it leaves something more to pay (settled_cents).
  def add_refund!(refund)
    payment = refund.payment
    before = unpaid_cents(amount_paid_cents)
    payment.update!(refunded_cents: payment.refunded_cents + refund.amount_cents)
    left = void? ? 0 : unpaid_cents(payments.unscope(:order).counted_sum.to_i) - before
    refund.settled_cents = refund.amount_cents - left.clamp(0, refund.amount_cents)
    insert_refund!(refund)
  end

  # Not validated here: a recorded one was, against the payment before this came off it.
  def insert_refund!(refund)
    refund.uid ||= SecureRandom.base58(BusinessOwned::UID_LENGTH)
    refund.save!(validate: false)
    refund
  end

  def unpaid_cents(paid)
    settled = deposit? ? deposit_settlement(paid).sum : 0
    [ total_cents - paid - settled - refund_credit_cents - refund_review_cents, 0 ].max
  end

  def decide!(refund, kind, amount_cents, by:, note: nil, due_on: nil, was: nil)
    decision = refund.decisions.create!(business:, kind:, amount_cents:, note:, decided_by: by)
    refund.decisions.reset
    apply_payments!(by:)
    ask_again!(due_on) if kind == "still_owed"
    record!(:refund_decided, by:, refund: refund.uid, decision: kind, was:, amount_cents:, currency:, reason: decision.note, due_on: (due_on&.iso8601 if kind == "still_owed"))
    ClientEvent.record!(client, :refund_decided, subject: self, by:, decision: kind, amount_cents:, currency:)
    Automation.skip_overdue_for(self, "A refund on it is part of a dispute.") if kind == "dispute" && never_chased?
    decisions_changed!
    decision
  end

  # After a decision, or a refund that failed: the quote's drafts credit what's left to credit, an open
  # Checkout page asks for what was due before, and a reminder the review held back has its turn.
  def decisions_changed!
    rework_drafts! if quote_id || job_id
    close_checkout_later
    Automation.resume_after_review(self) if outstanding? && !refund_review? && !never_chased?
  end

  # Some of a refund is part of a dispute, and none is for them to pay again: the part they were told to
  # pay again is never silenced.
  def never_chased?
    kinds = RefundDecision.live.where(refund: Refund.live.where(invoice_id: id)).distinct.pluck(:kind)
    kinds.include?("dispute") && kinds.exclude?("still_owed")
  end

  def reverse!(decision, reason:, by:)
    decision.update!(reversed_at: Time.current, reversed_by: by, reversal_reason: reason)
    decision.refund.decisions.reset
  end

  # Money due again, by a new date: reminders start over for it.
  def ask_again!(due_on)
    update_columns(due_on:, payment_terms: "custom", reminder_round: reminder_round + 1, updated_at: Time.current)
  end

  def new_due_date(value)
    date = value.is_a?(Date) ? value : (Date.iso8601(value.to_s) rescue nil)
    return yield("is missing") unless date
    return yield("can't be in the past") if date < business.today
    return yield("is too far away") if date > business.today + 2.years

    date
  end

  def fail!(refund, reason:, by: nil)
    refund.live_decisions.each { reverse!(_1, reason:, by:) }
    refund.update_columns(failed_at: Time.current, failure_reason: reason, updated_at: Time.current)
    refund.payment.update!(refunded_cents: [ refund.payment.refunded_cents - refund.amount_cents, 0 ].max)
    record!(:refund_failed, by:, refund: refund.uid, reason:, **refund.summary)
    ClientEvent.record!(client, :refund_failed, subject: self, by:, **refund.summary.except("detail"))
    apply_payments!(by:)
    decisions_changed!
    refund
  end

  def reported_refund(payment, reported)
    at = reported["created"] ? Time.zone.at(reported["created"].to_i) : Time.current
    refunds.new(business:, payment:, currency:, source: "online", provider_refund_id: reported["id"], amount_cents: reported["amount"].to_i,
                refunded_on: at.in_time_zone(business.time_zone).to_date)
  end

  # apply_payments!: what the refunds and their decisions come to, before the status.
  def settle_refunds!(paid)
    self.amount_refunded_cents = payments.unscope(:order).sum(:refunded_cents)
    live = Refund.live.where(invoice_id: id).includes(:decisions).to_a
    self.refund_credit_cents = live.flat_map(&:live_decisions).select(&:owed_back?).sum(&:amount_cents)
    self.refund_review_cents = 0
    self.refund_review_cents = [ live.sum(&:undecided_cents), [ total_cents - covered_cents(paid), 0 ].max ].min
  end
end
