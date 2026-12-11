# ACC-10 (RecentSignIn): "Confirm it's you" before a sensitive change — the account's password, or
# Google for an account that has it linked. Then back to the account page.
class Users::RecentSignInsController < ApplicationController
  include RecentSignIn
  impersonation :blocked
  before_action :authenticate_user!
  rate_limit to: 5, within: 10.minutes, only: :create, by: -> { current_user.id },
             with: -> { redirect_to new_recent_sign_in_path, alert: "Too many tries. Wait a few minutes and try again." }

  # ?return_to= a page of the account area (the account page's Google card uses it).
  def new
    path = params[:return_to]
    session[:recent_sign_in_return_to] = path if path.is_a?(String) && path.start_with?("/users/") && !path.start_with?("//")
  end

  def create
    unless current_user.password_set? && current_user.valid_password?(params[:password].to_s)
      flash.now[:alert] = "That password didn't match."
      return render(:new, status: :unprocessable_content)
    end

    stamp_recent_sign_in!
    path = session.delete(:recent_sign_in_return_to)
    redirect_to(path.is_a?(String) && path.start_with?("/users/") && !path.start_with?("//") ? path : edit_user_registration_path)
  end
end
