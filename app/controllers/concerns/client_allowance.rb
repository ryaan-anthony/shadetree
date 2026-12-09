# #615 (BIL-03): plans meter clients served. The first quote sent, visit scheduled or invoice sent
# for a client not yet served this period waits once the plan's limit is reached; clients already
# served keep working. Checked before the action (to say so plainly), and again inside its
# transaction with the business row locked, so two first actions at the boundary can't both take
# the last place.
module ClientAllowance
  extend ActiveSupport::Concern

  class LimitReached < StandardError; end

  private

  def client_allowed?(client) = current_business.entitlements.can_serve?(client)

  def claim_client_allowance!(client)
    return if current_business.entitlements.unlimited?(:clients_served) # nothing to race for

    current_business.lock!
    raise LimitReached unless Entitlements.for(current_business).can_serve?(client)
  end

  # Redirects with the plain message, and the toast's "See plans" link (flash[:upgrade]).
  def refuse_new_client(path)
    redirect_to path, alert: client_limit_message, flash: { upgrade: true }
  end

  def client_limit_message = helpers.client_limit_message(current_business.entitlements)
end
