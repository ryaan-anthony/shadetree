# BIL-07 (#626): where a closure notice's links land ("Sign in to keep it", "Export your data").
# Signing in is enough when it's the business already open (BusinessContext keeps it); someone
# in another business gets a button to switch to it (a POST, as the switcher's is). A business
# that's gone, or one they're not on, gets the same plain page (404), so it gives nothing away.
class Admin::OpenBusinessesController < Admin::BaseController
  impersonation :blocked
  allow_any_member

  def show
    membership = current_user.business_users.active.joins(:business).find_by(businesses: { uid: params[:business].to_s })
    return render(:unavailable, status: :not_found) unless membership

    @business = membership.business
    @to = "data" if params[:to] == "data"
    redirect_to(@to ? admin_data_exports_path : admin_root_path) if @business == current_business
  end
end
