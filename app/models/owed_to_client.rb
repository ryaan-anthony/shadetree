# PAY-08, QTE-09 (owner, 2026-12-22): what a business does about money it owes a client once nothing
# is left to bill (BillingLedger#summary's owed). It depends on whether the client has paid:
#
# - :bill_again: the discount left over fits on an invoice they haven't paid. Void it and bill the
#   work again: that invoice is then the last, so it takes the discount.
# - :void: a progress invoice they haven't paid, all of it for work that isn't happening.
# - :refund: they've paid at least that much.
# - :refund_later: they haven't yet, and no one invoice can be voided to put it right.
#
#   OwedToClient.new(ledger, cents).step, .invoice (the one to void)
class OwedToClient
  attr_reader :cents

  # discount: whether all of it is the quote's discount left over (known already when the dialogs ask).
  def initialize(ledger, cents, discount: ledger.discount_left_over_cents == cents)
    @ledger, @cents, @discount = ledger, cents, discount
  end

  def step
    if invoice then @discount ? :bill_again : :void
    elsif invoices.sum(&:amount_paid_cents) >= cents then :refund
    else :refund_later
    end
  end

  # The newest that will do: sent, nothing paid on it, and nothing on a later invoice credits it.
  def invoice
    return @invoice if defined?(@invoice)

    @invoice = invoices.reverse.find do |item|
      next unless item.status == "sent" && (@discount ? item.kind == "work" && item.total_cents >= cents && !item.client.erased? : item.progress? && item.total_cents == cents)

      item.voidable?
    end
  end

  private

  def invoices
    @invoices ||= begin
      scope = Invoice.where.not(status: "void").where.not(sent_at: nil)
      scope = @ledger.quote ? scope.where(quote_id: @ledger.quote.id) : scope.where(id: InvoiceJob.where(job_id: @ledger.jobs.map(&:id)).select(:invoice_id))
      scope.order(:sent_at, :id).to_a
    end
  end
end
