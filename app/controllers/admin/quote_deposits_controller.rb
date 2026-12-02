# PAY-07: Take a deposit on an approved quote: a draft deposit invoice for a fixed amount or a percent
# of the quote's total, at most what's still expected less deposits not yet applied. Office access
# only; another business's quotes aren't found.
class Admin::QuoteDepositsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :office

  def create
    quote = Quote.find_by_param!(params[:quote_id])
    invoice = QuoteDeposits.take!(quote, kind: params[:deposit_kind] == "percent" ? "percent" : "amount", value: params[:amount], by: current_user)
    redirect_to edit_admin_invoice_path(invoice), notice: "Deposit invoice #{invoice.number} started for quote #{quote.number}. Send it when it's ready."
  rescue QuoteDeposits::Refused, ActiveRecord::RecordInvalid => error
    flash[:deposit] = { "value" => params[:amount].to_s.first(20), "kind" => params[:deposit_kind].to_s.first(10), "message" => error.message.delete_prefix("Validation failed: ") }
    redirect_to admin_quote_path(quote), alert: "Couldn't take a deposit: #{error.message.delete_prefix("Validation failed: ")}"
  end
end
