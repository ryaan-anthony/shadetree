# ACC-10: sensitive account changes (setting a password, changing the email, removing Google
# sign-in, deleting the account) need a sign-in within WINDOW: the password, a Google sign-in, or
# confirming it's you again (Users::RecentSignInsController). A remembered browser doesn't count.
# The time is kept in the user's Warden session (config/initializers/recent_sign_in.rb), so it
# ends with the session.
module RecentSignIn
  extend ActiveSupport::Concern

  WINDOW = 10.minutes

  included do
    helper_method :recent_sign_in?, :signed_in_with_google?
  end

  private

  def recent_sign_in?
    user_signed_in? && warden.session(:user)["recent_at"].to_i > WINDOW.ago.to_i
  end

  def stamp_recent_sign_in! = warden.session(:user)["recent_at"] = Time.current.to_i

  # This browser's session began with Google (the operator console then asks for the password).
  # Kept on its UserSession, so it lasts through "Keep me signed in".
  def signed_in_with_google? = user_signed_in? && current_user_session&.via_google? == true

  def mark_signed_in_with_google! = current_user_session&.update_column(:via_google, true)

  # Sends the person to confirm it's them, then back to `return_to` (a path on the account page).
  def require_recent_sign_in(return_to)
    return true if recent_sign_in?

    session[:recent_sign_in_return_to] = return_to
    redirect_to new_recent_sign_in_path
    false
  end
end
