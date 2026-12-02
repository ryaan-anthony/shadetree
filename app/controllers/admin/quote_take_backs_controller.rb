# PAY-07: Take back on a quote: a refund left a deposit over-applied and no work invoice is left to
# take it back, so a take-back invoice bills it. Office access only.
class Admin::QuoteTakeBacksController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :office

  def create
    quote = Quote.find_by_param!(params[:quote_id])
    invoices = QuoteDeposits.take_back!(quote, by: current_user)
    redirect_to edit_admin_invoice_path(invoices.first), notice: "Invoice #{invoices.map(&:number).to_sentence} started to take back the refunded deposit. Send it when it's ready."
  rescue QuoteDeposits::Refused, ActiveRecord::RecordInvalid => error
    redirect_to admin_quote_path(quote), alert: "Couldn't take it back: #{error.message.delete_prefix("Validation failed: ")}"
  end
end
