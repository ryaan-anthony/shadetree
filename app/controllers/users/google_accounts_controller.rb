# ACC-10: the account page's Google sign-in settings. A Google-only account sets its own password
# here; Remove needs a password first, so nobody is locked out. Both need a recent sign-in.
class Users::GoogleAccountsController < ApplicationController
  include RecentSignIn
  impersonation :blocked
  before_action :authenticate_user!
  before_action -> { require_recent_sign_in(edit_user_registration_path(anchor: "google")) }

  def password
    return redirect_to(edit_user_registration_path, alert: "Change your password in the Password section.") if current_user.password_set?

    if current_user.set_own_password(params[:password].to_s, params[:password_confirmation].to_s)
      current_user.user_sessions.active.where.not(id: current_user_session&.id).update_all(revoked_at: Time.current)
      bypass_sign_in(current_user) # a new password signs out other browsers, not this one
      redirect_to edit_user_registration_path(anchor: "google"), notice: "Password set. You can sign in with it or with Google."
    else
      redirect_to edit_user_registration_path(anchor: "google"), alert: "Password not set: #{current_user.errors.full_messages.to_sentence}."
    end
  end

  def destroy
    return redirect_to(edit_user_registration_path(anchor: "google"), alert: "Set a password first, so you can still sign in.") unless current_user.password_set?

    current_user.unlink_google!
    redirect_to edit_user_registration_path(anchor: "google"), notice: "Google sign-in is off. Sign in with your email and password."
  end
end
