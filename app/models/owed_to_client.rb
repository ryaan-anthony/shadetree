# PAY-08, QTE-09 (owner, 2026-12-22): what a business does about money it owes a client once nothing
# is left to bill (BillingLedger#summary's owed). It depends on whether the client has paid:
#
# - :bill_again: it's all the quote's discount left over, and one invoice they haven't paid has the
#   work to take it. Void that one and bill it again: it's then the last, so it takes the discount.
# - :void: a progress invoice they haven't paid, all of it for work that isn't happening and none of it
#   given back already by a refund. What's still owed after that has its own step.
# - :bill_all_again: they've paid nothing, but no one invoice will do. Void them all, newest first
#   (the order credits need; a $0 one can hold discount too), and bill the work again.
# - :refund: they've paid, and owe nothing more.
# - A deposit paid for the work instead, so what they paid on its invoices doesn't reach what they're
#   owed: there's no payment to refund. Billed again, the invoice the deposit covered takes the discount,
#   and the deposit has that much more left to give back. That's :bill_again, or :refund_then_bill_again
#   when some of it is for what they did pay (refund_cents, first).
# - :refund_later: they've paid some (or been credited for a refund), so it can't all be voided, and
#   still owe some.
# - :void_unpaid: their details were erased, so nothing can be billed again (INS-02).
# - :review: a refund on one of them is waiting for a person to say what it was for (PAY-09).
# - :rounding: a few cents, from splitting the discount or its tax. Billing again could leave them too.
#
#   OwedToClient.new(ledger).step, .invoice (the one to void), .refund_cents (:refund_then_bill_again)
class OwedToClient
  # The most rounding leaves: a cent for each tax rate, and one for the discount.
  ROUNDING = 3

  attr_reader :cents

  def initialize(ledger, cents = ledger.summary[:owed])
    @ledger, @cents = ledger, cents
    @discount = ledger.discount_left_over_cents
  end

  def step
    return :rounding if cents <= ROUNDING
    return :review if invoices.any?(&:refund_review?)

    unpaid = invoices.select { _1.balance.positive? }
    if unpaid.any? && unpaid.none?(&:payments?) && unpaid.first.client.erased? then :void_unpaid
    elsif invoice then invoice.progress? ? :void : :bill_again
    elsif (unpaid.any? || short?) && invoices.none? { _1.payments? || _1.refund_credit_cents.positive? } then :bill_all_again
    elsif unpaid.any? then :refund_later
    elsif short? && covered then :refund_then_bill_again
    else :refund
    end
  end

  # The newest that will do: sent, nothing paid on it, and nothing on a later invoice credits it.
  def invoice
    return @invoice if defined?(@invoice)

    unpaid = invoices.reverse.select { _1.status == "sent" && _1.refund_credit_cents.zero? } # PAY-09: a credit would go with a void one
    @invoice = unpaid.find { takes_it?(_1) && _1.voidable? } || unpaid.find { all_owed?(_1) && _1.voidable? }
    @invoice ||= covered if covered && refund_cents.zero? && covered.voidable?
    @invoice
  end

  # What to refund before voiding the invoice the deposit covered: what they paid on it, and what they're
  # owed besides the discount it'll take.
  def refund_cents = covered ? refund_before(covered) : 0

  # That invoice, for :refund_then_bill_again (it can't be voided yet if they paid some of it).
  def covered
    return @covered if defined?(@covered)

    @covered = (invoices.reverse.find { covers?(_1) } if short? && invoices.none? { _1.balance.positive? })
  end

  private

  # Less was paid on the work's invoices than is owed, so refunds of those can't reach it. Not once their
  # details are erased: nothing can be billed again (INS-02).
  def short? = invoices.any? && !invoices.first.client.erased? && invoices.sum(&:amount_paid_cents) < cents

  def covers?(item)
    item.kind == "work" && @discount.positive? && !item.credited_later? && @ledger.takes_discount_left?(item) && refund_before(item).between?(0, cents - 1)
  end

  # Voiding it drops the credit for any refund on it, so that counts as owed again.
  def refund_before(item) = item.amount_paid_cents + cents + item.refund_credit_cents - @discount

  def takes_it?(item) = item.kind == "work" && @discount.positive? && cents == @discount && @ledger.takes_discount_left?(item)

  # All of it for work that isn't happening, and still owed: a refund that was owed back can have
  # given some of it already, and voiding it all would then give that part twice (#772).
  def all_owed?(item) = item.total_cents <= cents + ROUNDING && @ledger.all_over_billed?(item)

  # The work's: a deposit is money held for it, not payment of it.
  def invoices
    @invoices ||= begin
      scope = Invoice.where(kind: %w[work progress]).where.not(status: "void").where.not(sent_at: nil)
      scope = @ledger.quote ? scope.where(quote_id: @ledger.quote.id) : scope.where(id: InvoiceJob.where(job_id: @ledger.jobs.map(&:id)).select(:invoice_id))
      scope.order(:sent_at, :id).to_a
    end
  end
end
