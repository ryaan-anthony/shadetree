# NTF-07: staff record that a client agreed to texts, and how, or turn them off for a client who
# asked. Only the client's own START undoes a STOP, so there's nothing here for that.
class Admin::TextConsentsController < Admin::BaseController
  impersonation :blocked # OPS-03: support can't say a client agreed
  requires_permission :office
  before_action { @client = Client.find_by_param!(params[:client_id]) }

  def create
    return back(alert: TextMessage::REASONS[TextGateway.on? ? "not_on_plan" : "switched_off"]) unless TextPolicy.available?(current_business)
    asked = @client.service_requests.where.not(text_wording: nil).find_by_param!(params[:request]) if params[:request].present?
    return back(alert: "Choose how they agreed.") unless asked || TextConsent::ASKED.key?(params[:how])

    consent = TextConsent.give!(@client, number: asked ? asked.contact_phone : params[:number], source: "staff", how: asked ? "request_form" : params[:how],
                                         wording: asked&.text_wording || TextConsent::STAFF_WORDING, by: current_user, service_request: asked, at: asked&.created_at || Time.current)
    consent ? back(notice: "#{@client.display_name} gets texts now.") : back(alert: "That isn't one of their numbers that can get texts.")
  end

  def destroy
    TextConsent.active.where(client: @client).find_each { _1.end!("staff", by: current_user) }
    back(notice: "#{@client.display_name} won't get texts.")
  end

  private

  def back(**flash) = redirect_to(params[:from] == "messages" ? admin_conversation_path(@client) : admin_client_path(@client, anchor: "client-texts"), **flash)
end
