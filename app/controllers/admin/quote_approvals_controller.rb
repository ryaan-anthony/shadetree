# QTE-05: Owners and Admins record an approval the client gave another way (on the phone, in
# person), with who approved and a required note. Recorded with who did it; no client email.
class Admin::QuoteApprovalsController < Admin::BaseController
  # OPS-03: what support may do while viewing as a member
  impersonation :allowed
  requires_permission :office

  def create
    @quote = Quote.find_by_param!(params[:quote_id])
    @quote.record_response!(:approve, by: current_user, **params.expect(quote_response: %i[signer_name message]).to_h.symbolize_keys)
    note = " #{Quote::JOB_NEEDS_PROPERTY}" if @quote.reload.automatic_job_waiting_for_property? # #495
    redirect_after_setup_step admin_quote_path(@quote), notice: "Quote #{@quote.number} marked approved.#{note}" # #618
  rescue ActiveRecord::RecordInvalid => error
    # The quote page again, with the dialog open on what they typed.
    @approval_form = error.record
    @quote.reload
    @activity = QuoteActivity.for(@quote)
    @sends_by_revision = @quote.sends_by_revision
    render "admin/quotes/show", status: :unprocessable_content
  rescue Quote::SchedulePassed => error # JOB-10
    redirect_to admin_quote_path(@quote), alert: "Quote #{@quote.number} can't be marked approved: #{error.message.sub(/ Ask .*\z/, "")} Revise it with new dates."
  rescue Quote::NotOpen
    reason = @quote.reload.past_expiry? ? "it has expired" : "it's #{@quote.state_label.downcase}"
    redirect_to admin_quote_path(@quote), alert: "Quote #{@quote.number} can't be marked approved: #{reason}."
  end
end
