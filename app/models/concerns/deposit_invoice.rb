# PAY-07: deposit and take-back invoices (QuoteDeposits does the arithmetic).
#
# - A deposit bills an approved quote up front: one untaxed line, no discount, at most the quote's
#   still expected less deposits not yet applied. Checked at every draft save and when it's first
#   sent (or paid on the spot), under the quote's lock.
# - A take-back bills back a refunded deposit's over-applied money when no work invoice is left to
#   take it: one untaxed line, at most what's over-applied on its deposit.
# - Paying a deposit, or a refund on one, changes what the quote's work drafts apply: they're
#   worked out again (BillingCredits#rework_drafts!).
# - A deposit owes its total less what covers it (Invoice#covered_cents): max(paid + taken back,
#   settled) + released. Once a work invoice that went out has applied it, that money is settled
#   (`deposit_settled_cents`, the most ever applied: voiding the work invoice doesn't lower it, so a
#   refund before the void isn't asked for again). A refund after applying is taken back once, by a
#   take-back (credit or invoice, `deposit_taken_back_cents` once it's billed), and the deposit
#   never reopens to ask for it again. Both follow each work invoice that applies or takes it back
#   going out or being voided, and each take-back invoice being sent or voided.
# - Stop asking (release!): a deposit with payments can't be voided, so when there's nothing left
#   for the rest of it to come off, staff stop asking for the rest (`deposit_released_cents`).
module DepositInvoice
  extend ActiveSupport::Concern

  included do
    belongs_to :deposit_invoice, class_name: "Invoice", optional: true # a take-back's deposit

    validate :deposit_is_one_untaxed_line, if: -> { deposit_kind? && status_in_database.in?([ nil, "draft" ]) }
    validate :deposit_within_the_cap, if: -> { deposit? && status_in_database.in?([ nil, "draft" ]) && errors.empty? }
    validate :take_back_within_what_is_over_applied, if: -> { take_back? && status_in_database.in?([ nil, "draft" ]) && errors.empty? }
    after_save :settle_deposits!, if: -> { kind.in?(%w[work take_back]) && quote_id && (saved_change_to_sent_at? || (saved_change_to_status? && void?)) }
  end

  # PAY-07: each deposit this invoice applies or takes back (a take-back invoice: its deposit)
  # follows what's been billed of it: settled (the most work invoices that went out have applied
  # of it), taken back (credits on work invoices that went out, take-back invoices sent), and its
  # status with them.
  def settle_deposits!
    ids = take_back? ? [ deposit_invoice_id ] : credits.select { _1.kind.in?(%w[deposit take_back]) }.map(&:source_invoice_id).uniq
    DepositInvoice.settle!(ids)
  end

  def self.settle!(ids)
    return if ids.compact.empty?

    credits = InvoiceCredit.counted.where(source_invoice_id: ids, kind: %w[deposit take_back]).group(:source_invoice_id, :kind).sum(:amount_cents)
    invoices = Invoice.where(deposit_invoice_id: ids, kind: "take_back").where.not(sent_at: nil).where.not(status: "void").group(:deposit_invoice_id).sum(:total_cents)
    Invoice.where(id: ids, kind: "deposit").order(:id).each do |deposit|
      settled = [ credits.fetch([ deposit.id, "deposit" ], 0), deposit.deposit_settled_cents ].max
      taken_back = credits.fetch([ deposit.id, "take_back" ], 0) + invoices.fetch(deposit.id, 0)
      next if [ deposit.deposit_settled_cents, deposit.deposit_taken_back_cents ] == [ settled, taken_back ]

      deposit.update_columns(deposit_settled_cents: settled, deposit_taken_back_cents: taken_back)
      deposit.apply_payments! if deposit.sent_at
    end
  end

  # What the rest of a deposit with payments is when staff stop asking for it: its balance, offered
  # once there's nothing left for it to come off (QuoteDeposits#releasable?).
  def release!(by:)
    transaction do
      lock_with_quote!
      raise ArgumentError, "Only a sent deposit that can't be voided stops asking for the rest: void it instead." unless deposit? && sent_at && !void? && !voidable?

      rest = balance.cents
      raise ArgumentError, "#{number} isn't asking for anything." unless rest.positive?

      update_columns(deposit_released_cents: deposit_released_cents + rest)
      record!(:deposit_released, by:, amount_cents: rest, currency:)
      apply_payments!(by:)
      close_checkout_later # PAY-04: an open Checkout page asks for what's no longer owed
    end
  end

  # PAY-07: what covers a deposit beyond its payments, as rows under Paid so its page adds up:
  # money that came off work invoices and was then refunded (or lost in a dispute), and the rest
  # staff stopped asking for. Cents; zero for any other invoice.
  def deposit_refunded_after_applying_cents = [ covered_cents - deposit_released_cents.to_i - amount_paid_cents, 0 ].max
  def deposit_released = Money.new(deposit_released_cents.to_i, currency)
  def deposit_refunded_after_applying = Money.new(deposit_refunded_after_applying_cents, currency)

  # "Deposit" on staff and client pages, beside its number.
  def kind_note
    if deposit? then "Deposit for #{quote&.number}"
    elsif take_back? then "Deposit refunded on #{deposit_invoice&.number}"
    end
  end

  private

  def deposit_is_one_untaxed_line
    noun = deposit? ? "A deposit" : "A take-back"
    errors.add(:base, "#{noun} needs an approved quote.") if quote.nil? || (deposit? && !quote.approved?)
    errors.add(:base, QuoteDeposits::RECURRING) if deposit? && quote&.recurring?
    errors.add(:base, "A take-back names the deposit it takes back.") if take_back? && (deposit_invoice.nil? || deposit_invoice.quote_id != quote_id || !deposit_invoice.deposit?)
    lines = current_line_items
    return errors.add(:base, "#{noun} has one line, its amount.") unless lines.one?

    line = lines.first
    errors.add(:base, "#{noun} isn't taxed: tax is charged on the work's invoices.") if line.taxable
    errors.add(:base, "#{noun} has no discount.") if line.discount_kind.present? || discount_kind.present?
    errors.add(:base, "#{noun} must be more than $0.00.") unless line.quantity.to_d.positive? && line.unit_price_cents.to_i.positive?
  end

  def deposit_within_the_cap
    QuoteWork.lock!(quote_id)
    room = QuoteDeposits.new(quote, except: self).room_cents
    errors.add(:base, QuoteDeposits.limit_message(quote, room)) if totals.total.cents > room
  end

  def take_back_within_what_is_over_applied
    QuoteWork.lock!(quote_id)
    over = QuoteDeposits.new(quote, except: self).deposits.find { _1.invoice.id == deposit_invoice_id }&.over_applied.to_i
    return if totals.total.cents <= over

    errors.add(:base, "Only #{Money.new(over, currency).format} of #{deposit_invoice.number} is over-applied, so that's the most to take back.")
  end
end
