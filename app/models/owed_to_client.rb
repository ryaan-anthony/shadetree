# PAY-08, QTE-09 (owner, 2026-12-22): what a business does about money it owes a client once nothing
# is left to bill (BillingLedger#summary's owed). It depends on whether the client has paid:
#
# - :bill_again: it's all the quote's discount left over, and one invoice they haven't paid has the
#   work to take it. Void that one and bill it again: it's then the last, so it takes the discount.
# - :void: a progress invoice they haven't paid, all of it for work that isn't happening.
# - :bill_all_again: they've paid nothing, but no one invoice will do. Void them all, newest first
#   (the order credits need), and bill the work again.
# - :refund: they've paid, and owe nothing more.
# - :refund_later: they've paid some, so it can't all be voided, and still owe some.
# - :void_unpaid: their details were erased, so nothing can be billed again (INS-02).
#
#   OwedToClient.new(ledger).step, .invoice (the one to void)
class OwedToClient
  attr_reader :cents

  def initialize(ledger, cents = ledger.summary[:owed])
    @ledger, @cents = ledger, cents
    @discount = ledger.discount_left_over_cents
  end

  def step
    unpaid = invoices.select { _1.balance.positive? }
    if unpaid.any? && unpaid.first.client.erased? then :void_unpaid
    elsif invoice then @discount.positive? ? :bill_again : :void
    elsif unpaid.any? && invoices.none?(&:payments?) then :bill_all_again
    elsif unpaid.any? then :refund_later
    else :refund
    end
  end

  # The newest that will do: sent, nothing paid on it, and nothing on a later invoice credits it.
  def invoice
    return @invoice if defined?(@invoice)

    @invoice = invoices.reverse.find { |item| item.status == "sent" && settles?(item) && item.voidable? }
  end

  private

  def settles?(item)
    return item.progress? && item.total_cents == cents if @discount.zero?

    item.kind == "work" && cents == @discount && @ledger.takes_discount_left?(item)
  end

  # The work's: a deposit is money held for it, not payment of it.
  def invoices
    @invoices ||= begin
      scope = Invoice.where(kind: %w[work progress]).where.not(status: "void").where.not(sent_at: nil)
      scope = @ledger.quote ? scope.where(quote_id: @ledger.quote.id) : scope.where(id: InvoiceJob.where(job_id: @ledger.jobs.map(&:id)).select(:invoice_id))
      scope.order(:sent_at, :id).to_a
    end
  end
end
