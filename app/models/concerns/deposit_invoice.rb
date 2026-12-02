# PAY-07: deposit and take-back invoices (QuoteDeposits does the arithmetic).
#
# - A deposit bills an approved quote up front: one untaxed line, no discount, at most the quote's
#   still expected less deposits not yet applied. Checked at every draft save and when it's first
#   sent (or paid on the spot), under the quote's lock.
# - A take-back bills back a refunded deposit's over-applied money when no work invoice is left to
#   take it: one untaxed line, at most what's over-applied on its deposit.
# - Paying a deposit, or a refund on one, changes what the quote's work drafts apply: they're
#   worked out again (BillingCredits#rework_drafts!).
# - A deposit owes max(total − max(paid, applied), 0) (Invoice#covered_cents): once a work invoice
#   that went out has applied it, that money is settled. A refund after applying is then taken back
#   once, by a take-back (credit or invoice), and the deposit never reopens to ask for it again.
#   `deposit_applied_cents` follows each work invoice that applies it going out or being voided.
module DepositInvoice
  extend ActiveSupport::Concern

  included do
    belongs_to :deposit_invoice, class_name: "Invoice", optional: true # a take-back's deposit

    validate :deposit_is_one_untaxed_line, if: -> { deposit_kind? && status_in_database.in?([ nil, "draft" ]) }
    validate :deposit_within_the_cap, if: -> { deposit? && status_in_database.in?([ nil, "draft" ]) && errors.empty? }
    validate :take_back_within_what_is_over_applied, if: -> { take_back? && status_in_database.in?([ nil, "draft" ]) && errors.empty? }
    after_save :settle_deposits!, if: -> { kind == "work" && quote_id && (saved_change_to_sent_at? || (saved_change_to_status? && void?)) }
  end

  # PAY-07: each deposit this invoice's credits point at takes what work invoices that went out have
  # applied of it, and its status follows (an over-applied deposit is settled, not reopened).
  def settle_deposits!
    ids = credits.select { _1.kind == "deposit" }.map(&:source_invoice_id).uniq
    return if ids.empty?

    applied = InvoiceCredit.counted.where(source_invoice_id: ids, kind: "deposit").group(:source_invoice_id).sum(:amount_cents)
    Invoice.where(id: ids, kind: "deposit").order(:id).each do |deposit|
      cents = applied.fetch(deposit.id, 0)
      next if deposit.deposit_applied_cents == cents

      deposit.update_columns(deposit_applied_cents: cents)
      deposit.apply_payments! if deposit.sent_at
    end
  end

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
