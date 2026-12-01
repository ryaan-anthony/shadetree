# Unconfirmed users can set up their business but can't send anything to clients (ACC-01).
# Every action that emails or texts a client (sending a quote, invoice, reminder) declares:
#
#   before_action :require_confirmed_sender, only: :deliver
#
# The send itself should also check user.can_send_to_clients? where it isn't a request
# (for example a job enqueued by that user).
#
# Sending a quote or invoice also needs a way for the client to reach the business: a phone or
# an email (#519). Those actions declare
#
#   before_action -> { require_reachable_business(@quote) }, only: :create
module ConfirmedSender
  extend ActiveSupport::Concern

  private

  def require_confirmed_sender
    return if current_user&.can_send_to_clients?

    message = "Confirm your email address before sending anything to clients. Check your inbox for the link."
    respond_to do |format|
      format.html { redirect_back_or_to admin_root_path, alert: message }
      format.any { head :forbidden }
    end
  end

  NEEDS_CONTACT = "Add your business phone or email in Settings before sending, so your client can reach you.".freeze

  def require_reachable_business(document)
    return if document.contact_reachable?

    respond_to do |format|
      format.html { redirect_back_or_to admin_root_path, alert: NEEDS_CONTACT }
      format.any { head :forbidden }
    end
  end
end
