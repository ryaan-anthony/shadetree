# #615 (BIL-03): plans meter clients served. Once the plan's limit is reached, new work for a
# client not yet served this period waits (a quote's first send, a job's first booking, an invoice
# tied to no job or quote); follow-on work and clients already served keep working. Checked before the action (to say so plainly), and again inside its
# transaction with the business row locked, so two first actions at the boundary can't both take
# the last place.
module ClientAllowance
  extend ActiveSupport::Concern

  class LimitReached < StandardError; end

  private

  # `work`: the quote, job (for a booking) or invoice. Follow-on work always may (Entitlements#allows?).
  def client_allowed?(work) = current_business.entitlements.allows?(work)

  def claim_client_allowance!(work)
    return if current_business.entitlements.unlimited?(:clients_served) || !Entitlements.new_work?(work) # nothing to race for

    current_business.lock!
    raise LimitReached unless Entitlements.for(current_business).allows?(work)
  end

  # Redirects with the plain message, and the toast's "See plans" link (flash[:upgrade]).
  def refuse_new_client(path)
    redirect_to path, alert: client_limit_message, flash: { upgrade: true }
  end

  def client_limit_message = helpers.client_limit_message(current_business.entitlements)
end
