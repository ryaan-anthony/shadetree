# #673: "Send the link again" beside an unconfirmed business or location email (Settings).
class Admin::ContactEmailConfirmationsController < Admin::BaseController
  impersonation :blocked # it emails an address in the member's name
  requires_permission :business_settings

  def create
    record = params[:location].present? ? Location.find_by_param!(params[:location]) : current_business
    back = record.is_a?(Location) ? edit_admin_location_path(record) : edit_admin_business_path(anchor: "contact-details")
    result = ContactEmailConfirmation.request(record, by: current_user)
    redirect_to back, notice: ContactEmailConfirmation.notice(result, record.email) || "#{record.email} is confirmed."
  end
end
