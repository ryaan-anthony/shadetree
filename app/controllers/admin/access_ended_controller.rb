# #583: what someone sees after every business they belonged to has deactivated them: which
# access ended, any business they can still use, and sign out. Never business setup, which is
# for people who have never been on a team (Admin::BaseController#require_business_setup).
class Admin::AccessEndedController < Admin::BaseController
  impersonation :blocked
  skip_before_action :require_business_setup
  allow_without_business

  def show
    return redirect_to(admin_root_path) if current_business

    memberships = current_user.business_users.includes(:business).order(deactivated_at: :desc, id: :desc).to_a
    return redirect_to(new_admin_business_path) if memberships.empty?

    @ended = memberships.reject(&:active?).map(&:business)
    @other_businesses = memberships.select(&:active?).map(&:business).reject(&:suspended?)
  end
end
