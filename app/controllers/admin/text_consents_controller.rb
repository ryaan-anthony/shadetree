# NTF-07: staff record that a client agreed to texts, and how, or turn them off for a client who
# asked. Only the client's own START undoes a STOP, so there's nothing here for that.
class Admin::TextConsentsController < Admin::BaseController
  impersonation :blocked # OPS-03: support can't say a client agreed
  requires_permission :office
  before_action { @client = Client.find_by_param!(params[:client_id]) }

  def create
    return back(alert: "Text messages are part of the Business plan.") unless TextPolicy.available?(current_business)
    return back(alert: "Choose how they agreed.") unless TextConsent::HOW.key?(params[:how])

    consent = TextConsent.give!(@client, number: params[:number], source: "staff", how: params[:how], wording: TextConsent::STAFF_WORDING, by: current_user)
    consent ? back(notice: "#{@client.display_name} gets texts now.") : back(alert: "That isn't one of their numbers that can get texts.")
  end

  def destroy
    TextConsent.active.where(client: @client).find_each { _1.end!("staff", by: current_user) }
    back(notice: "#{@client.display_name} won't get texts.")
  end

  private

  def back(**flash) = redirect_to(admin_client_path(@client, anchor: "client-texts"), **flash)
end
