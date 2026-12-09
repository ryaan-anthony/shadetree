# BIL-07 (#626): where a closure notice's links land ("Sign in to keep it", "Export your data").
# Signing in is enough when it's the business already open (BusinessContext keeps it); someone
# in another business gets a button to switch to it (a POST, as the switcher's is).
class Admin::OpenBusinessesController < Admin::BaseController
  impersonation :blocked
  allow_any_member

  def show
    membership = current_user.business_users.active.joins(:business).find_by!(businesses: { uid: params[:business].to_s })

    @business = membership.business
    @to = "data" if params[:to] == "data"
    redirect_to(@to ? admin_data_exports_path : admin_root_path) if @business == current_business
  end
end
