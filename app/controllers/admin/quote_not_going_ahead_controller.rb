# QTE-09: staff mark a line's to-do work "Not going ahead" (all of it, or part), with an optional
# note the client sees on their quote page, and undo it. No email: staff tell the client (owner,
# 2026-11-22). Office access only; a line is found by its key within the quote, so another
# business's (or quote's) lines aren't found.
class Admin::QuoteNotGoingAheadController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :office

  before_action :set_quote

  def create
    line = @quote.drop_work!(params[:key], quantity: params[:quantity], note: params[:note], by: current_user)
    redirect_to admin_quote_path(@quote, anchor: "progress"), notice: "#{line.name.presence || "Item"}: marked not going ahead. #{@quote.client.display_name}'s quote page shows it.#{discount_owed}"
  rescue Quote::WorkRefused => error
    redirect_to admin_quote_path(@quote, anchor: "progress"), alert: error.message
  end

  def destroy
    line = @quote.restore_work!(params[:key], by: current_user)
    redirect_to admin_quote_path(@quote, anchor: "progress"), notice: "#{line.name.presence || "Item"} is back to do."
  rescue Quote::WorkRefused => error
    redirect_to admin_quote_path(@quote, anchor: "progress"), alert: error.message
  end

  private

  # #759: said again once it's so, with where to find it.
  def discount_owed
    cents = BillingLedger.new(quote: @quote.reload).discount_left_over_cents
    " #{Money.new(cents, @quote.currency).format} of its discount is owed to them: it's yours to refund." if cents.positive?
  end

  def set_quote = @quote = Quote.find_by_param!(params[:quote_id])
end
