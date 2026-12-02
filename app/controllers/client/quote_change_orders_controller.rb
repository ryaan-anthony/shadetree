# QTE-10: the client approves or declines the change order waiting on their quote, on the quote's
# page through its link (QTE-05's typed name, terms and evidence; the snapshot is the proposed
# version). Once per change order: its row is locked and must still be open, and the page's
# version must match. Someone signed in to the business sees the page but can't answer (#491).
class Client::QuoteChangeOrdersController < ApplicationController
  # OPS-03: what support may do while viewing as a member
  impersonation :read_only
  include ClientLinkAccess

  before_action :require_change_order
  before_action :refuse_staff_answer # #491

  def approve
    keys = %i[signer_name terms_accepted]
    respond(:approve, params.fetch(:quote_response, {}).permit(*keys).to_h.symbolize_keys)
  end

  def decline = respond(:decline, params.fetch(:quote_response, {}).permit(:message).to_h.symbolize_keys)

  private

  def require_change_order
    return render_link_not_found unless @document.is_a?(Quote) && @document.client_visible?

    @change_order = @document.change_orders.find_by(uid: params[:change_order].to_s)
    redirect_to client_link_path(@client_link.token), alert: "This change isn't waiting for an answer any more." unless @change_order
  end

  def respond(action, attributes)
    unless @client_link.actions.include?(action.to_s)
      return redirect_to(client_link_path(@client_link.token), alert: "This link can't be used to answer. Ask #{@business.name} for a new one.")
    end

    attributes = attributes.merge(ip_address: request.remote_ip, user_agent: request.user_agent.to_s.first(500).presence, device: client_device)
    @response_action = action
    # Re-checked under a lock so a revoke that just committed wins (approving the quote itself used
    # the link's one-time approval; each change order is answered once by its own row's lock).
    recorded = ClientLink.transaction do
      @client_link.lock!.allows?(action) && @change_order.record_response!(action, link: @client_link, version: params[:version].presence || -1, **attributes)
    end
    return render_link_unavailable unless recorded

    redirect_to client_link_path(@client_link.token),
                notice: action == :approve ? "Thanks. #{@change_order.label} is approved and your quote is updated." : "#{@business.name} has been told you declined the change."
  rescue ActiveRecord::RecordInvalid => error
    @change_order_response = error.record
    render "client_links/show", status: :unprocessable_content
  rescue QuoteChangeOrder::Changed
    redirect_to client_link_path(@client_link.token), alert: "This change was updated after you opened it. Check it, then #{action == :approve ? "approve" : "decline"} again."
  rescue QuoteChangeOrder::NotOpen
    @change_order.reload
    alert = @change_order.expired? || @change_order.status == "expired" ? "This change has expired. Ask #{@business.name} to send it again." : "This change has already been answered."
    redirect_to client_link_path(@client_link.token), alert:
  rescue QuoteChangeOrder::Refused => error
    # Staff's words (billing limits) aren't for the client: they hear it can't apply yet, and the
    # office is told why.
    tell_office(error.message)
    redirect_to client_link_path(@client_link.token), alert: "This change can't be approved right now. #{@business.name} has been told and will be in touch."
  end

  def tell_office(reason)
    NotificationType.deliver("change_order_blocked", business: @business, subject: @document,
                             title: "#{@document.client.display_name} tried to approve #{@change_order.label.downcase} on quote #{@document.number}, but it can't apply",
                             body: reason, path: admin_quote_change_order_path(@document, @change_order))
  end

  # Answers from a staff viewer aren't recorded.
  def refuse_staff_answer
    return unless staff_viewer?

    redirect_to client_link_path(@client_link.token), alert: "You're signed in to #{@business.name}, so nothing was recorded. Sign out to answer as the client."
  end
end
