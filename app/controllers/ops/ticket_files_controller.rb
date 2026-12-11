# OPS-05: a screenshot on a support ticket, for operators: checked, then redirected to a
# short-lived file URL (StoredFileRedirect) (the page never links to a permanent one).
class Ops::TicketFilesController < Ops::BaseController
  include StoredFileRedirect

  def show
    ticket = Tenancy.across_businesses(reason: Ops::TicketsController::REASON) { SupportTicket.find_by!(uid: params[:ticket_id].to_s) }
    file = Tenancy.with_business(ticket.business) do
      ActiveStorage::Attachment.where(record_type: "SupportMessage", name: "files", record_id: ticket.messages.select(:id)).find_by!(id: params[:id])
    end
    redirect_to_stored_file(file, lifetime: Admin::SupportTicketFilesController::URL_LIFETIME)
  end
end
