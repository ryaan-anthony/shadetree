# PAY-05: a receipt for a payment staff recorded, when they choose to send one (PAY-04's online
# payments will send theirs the same way): what was received, how and when, and what's left.
class PaymentMailer < ClientMailer
  def receipt
    @payment = Payment.find_by(id: params[:payment_id])
    return skip_changed_document(subject: "Payment receipt", error: "The payment was deleted before the receipt went out.") unless @payment

    @invoice = @payment.invoice
    # What was left right after this payment, not when the email goes (a later one may be in).
    paid = @invoice.payments.unscope(:order).where(id: ..@payment.id).counted_sum.to_i # less refunds and lost disputes (PAY-04)
    @balance = Money.new([ @invoice.total_cents - @invoice.covered_cents(paid), 0 ].max, @invoice.currency) # PAY-07: as the invoice page counts it
    @still_owed = @invoice.still_owed(@balance) # #644: and on the other open invoices for the same work
    @link = @invoice.client_link!
    subject = custom_subject("payment_receipt", MessageTemplate::Values.invoice(@invoice, link: @link, balance: @balance))
    client_mail subject: subject || "Receipt for invoice #{@invoice.number} from #{@sender.name}"
  end

  # #582: a payment the client had a receipt for was deleted (a mistake fixed): what was removed
  # and what's left to pay now.
  def removed
    @invoice = Invoice.find(params[:invoice_id])
    @removed = params[:payment].to_h.stringify_keys
    @text = @invoice.payment_removed_text(@removed)
    @link = @invoice.client_link!
    client_mail subject: "A payment on invoice #{@invoice.number} from #{@sender.name} was removed"
  end
end
