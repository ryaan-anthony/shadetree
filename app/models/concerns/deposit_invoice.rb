# PAY-07: deposit and take-back invoices (QuoteDeposits does the arithmetic).
#
# - A deposit bills an approved quote up front: one untaxed line, no discount, at most the quote's
#   still expected less deposits not yet applied. Checked at every draft save and when it's first
#   sent (or paid on the spot), under the quote's lock.
# - A take-back bills back a refunded deposit's over-applied money when no work invoice is left to
#   take it: one untaxed line, at most what's over-applied on its deposit.
# - Paying a deposit, or a refund on one, changes what the quote's work drafts apply: they're
#   worked out again (BillingCredits#rework_drafts!).
# - A deposit owes its total less what covers it (Invoice#covered_cents): paid + refunded after
#   applying + released. Refunded after applying (`deposit_refunded_applied_cents`) is money that
#   came off work invoices that went out and was then refunded or lost in a dispute: at least
#   applied − paid, and it never shrinks when the client pays again, so a payment always lowers the
#   balance. Take-backs (credit or invoice) bring it back once; the deposit never asks for it again.
#   It's never more than what's applied or taken back: a void of the work invoice moves the rest to
#   released, so the balance doesn't move. Worked out whenever its payments, or a work or take-back
#   invoice for it, change (deposit_settlement).
# - Stop asking (release!): a deposit with payments can't be voided, so when there's nothing left
#   for the rest of it to come off, staff stop asking for the rest (`deposit_released_cents`).
module DepositInvoice
  extend ActiveSupport::Concern

  included do
    belongs_to :deposit_invoice, class_name: "Invoice", optional: true # a take-back's deposit

    validate :deposit_is_one_untaxed_line, if: -> { deposit_kind? && status_in_database.in?([ nil, "draft" ]) }
    validate :deposit_within_the_cap, if: -> { deposit? && status_in_database.in?([ nil, "draft" ]) && errors.empty? }
    validate :take_back_within_what_is_over_applied, if: -> { take_back? && status_in_database.in?([ nil, "draft" ]) && errors.empty? }
    after_save :settle_deposits!, if: -> { kind.in?(%w[work take_back]) && (quote_id || job_id) && (saved_change_to_sent_at? || (saved_change_to_status? && void?)) }
  end

  # What a deposit is for: its quote, or (#645) a job without a quote.
  def deposit_source = quote || job

  # PAY-07: each deposit this invoice applies or takes back (a take-back invoice: its deposit)
  # works out what covers it again, and its status with it.
  def settle_deposits!
    ids = take_back? ? [ deposit_invoice_id ] : credits.select { _1.kind.in?(%w[deposit take_back]) }.map(&:source_invoice_id).uniq
    Invoice.where(id: ids.compact, kind: "deposit").where.not(sent_at: nil).where.not(status: "void").order(:id).each do |deposit|
      deposit.apply_payments! if deposit.deposit_settlement(deposit.amount_paid_cents) != [ deposit.deposit_refunded_applied_cents, deposit.deposit_released_cents ]
    end
  end

  # [refunded after applying, released] for a deposit paid `paid` cents, from what work invoices
  # that went out apply of it and take-backs billed for it (credits on work invoices that went out,
  # take-back invoices sent). Refunded after applying is at least applied − paid and what's taken
  # back, and a new payment doesn't lower it (it lowers the balance instead), unless paid already
  # covers the rest of the deposit (a refund put back, a dispute won). It's at most what's applied
  # or taken back: past that (a void after the refund) the rest is released, not asked for again.
  def deposit_settlement(paid)
    credits = InvoiceCredit.counted.where(source_invoice_id: id, kind: %w[deposit take_back]).group(:kind).sum(:amount_cents)
    applied = credits.fetch("deposit", 0)
    taken_back = credits.fetch("take_back", 0) + Invoice.where(deposit_invoice_id: id, kind: "take_back").where.not(sent_at: nil).where.not(status: "void").sum(:total_cents)
    released = deposit_released_cents.to_i
    refunded = [ deposit_refunded_applied_cents.to_i, applied - paid, taken_back ].max
    refunded = [ refunded, [ total_cents - paid - released - refund_credit_cents.to_i, taken_back, 0 ].max ].min
    most = [ applied, taken_back ].max
    [ [ refunded, most ].min, released + [ refunded - most, 0 ].max ]
  end

  # What the rest of a deposit with payments is when staff stop asking for it: its balance, offered
  # once there's nothing left for it to come off (QuoteDeposits#releasable?).
  def release!(by:)
    transaction do
      lock_with_quote!
      raise ArgumentError, "Only a sent deposit that can't be voided stops asking for the rest: void it instead." unless deposit? && sent_at && !void? && !voidable?

      rest = balance.cents
      raise ArgumentError, "#{number} isn't asking for anything." unless rest.positive?

      ledger = QuoteDeposits.for(deposit_source)
      entry = ledger.deposits.find { _1.invoice.id == id }
      raise ArgumentError, "#{deposit_source.number} still has work to bill: what's paid of #{number} comes off it." unless entry && ledger.releasable?(entry)

      update_columns(deposit_released_cents: deposit_released_cents + rest)
      record!(:deposit_released, by:, amount_cents: rest, currency:)
      apply_payments!(by:)
      close_checkout_later # PAY-04: an open Checkout page asks for what's no longer owed
    end
  end

  # PAY-07: what covers a deposit beyond its payments, as rows under Paid so its page adds up:
  # money that came off work invoices and was then refunded (or lost in a dispute), and the rest
  # staff stopped asking for. Cents; zero for any other invoice.
  def deposit_released = Money.new(deposit_released_cents.to_i, currency)
  def deposit_refunded_after_applying = Money.new(deposit_refunded_applied_cents.to_i, currency)

  # "Deposit" on staff and client pages, beside its number.
  def kind_note
    if deposit? then "Deposit for #{deposit_source&.number}"
    elsif take_back? then "Deposit refunded on #{deposit_invoice&.number}"
    end
  end

  private

  # Invoice#apply_payments!: a deposit's settlement, before its status.
  def settle_deposit!(paid)
    refunded, released = deposit_settlement(paid)
    record!(:deposit_released, amount_cents: released - deposit_released_cents, currency:, after_void: true) if released > deposit_released_cents
    assign_attributes(deposit_refunded_applied_cents: refunded, deposit_released_cents: released)
  end

  def deposit_is_one_untaxed_line
    noun = deposit? ? "A deposit" : "A take-back"
    errors.add(:base, "#{noun} needs an approved quote, or a job without one.") if deposit_source.nil? || (deposit? && quote && !quote.approved?) || (job && quote.nil? && job.quote_id)
    errors.add(:base, "A take-back names the deposit it takes back.") if take_back? && (deposit_invoice.nil? || deposit_invoice.deposit_source != deposit_source || !deposit_invoice.deposit?)
    lines = current_line_items
    return errors.add(:base, "#{noun} has one line, its amount.") unless lines.one?

    line = lines.first
    errors.add(:base, "#{noun} isn't taxed: tax is charged on the work's invoices.") if line.taxable
    errors.add(:base, "#{noun} has no discount.") if line.discount_kind.present? || discount_kind.present?
    errors.add(:base, "#{noun} must be more than $0.00.") unless line.quantity.to_d.positive? && line.unit_price_cents.to_i.positive?
  end

  def deposit_within_the_cap
    lock_billing!
    room = QuoteDeposits.for(deposit_source, except: self).room_cents
    errors.add(:base, QuoteDeposits.limit_message(deposit_source, room)) if totals.total.cents > room
  end

  def take_back_within_what_is_over_applied
    lock_billing!
    over = QuoteDeposits.for(deposit_source, except: self).deposits.find { _1.invoice.id == deposit_invoice_id }&.over_applied.to_i
    return if totals.total.cents <= over

    errors.add(:base, "Only #{Money.new(over, currency).format} of #{deposit_invoice.number} is over-applied, so that's the most to take back.")
  end
end
