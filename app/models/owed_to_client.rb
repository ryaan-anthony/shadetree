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
# - :refund_later: they've paid some (or been credited for a refund), so it can't all be voided, and
#   still owe some.
# - :void_unpaid: their details were erased, so nothing can be billed again (INS-02).
# - :review: a refund on one of them is waiting for a person to say what it was for (PAY-09).
# - :rounding: a few cents, from splitting the discount or its tax. Billing again could leave them too.
#
#   OwedToClient.new(ledger).step, .invoice (the one to void)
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
    elsif unpaid.any? && invoices.none? { _1.payments? || _1.refund_credit_cents.positive? } then :bill_all_again
    elsif unpaid.any? then :refund_later
    else :refund
    end
  end

  # The newest that will do: sent, nothing paid on it, and nothing on a later invoice credits it.
  def invoice
    return @invoice if defined?(@invoice)

    unpaid = invoices.reverse.select { _1.status == "sent" && _1.refund_credit_cents.zero? } # PAY-09: a credit would go with a void one
    @invoice = unpaid.find { takes_it?(_1) && _1.voidable? } || unpaid.find { all_owed?(_1) && _1.voidable? }
  end

  private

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
