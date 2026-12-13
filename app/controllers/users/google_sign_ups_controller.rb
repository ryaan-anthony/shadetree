# ACC-10: someone new coming back from Google finishes their account here: their name (from
# Google, editable) and the terms and privacy policy, recorded as on sign-up (MKT-03). The
# account is confirmed (Google verified the address) and has no password until they set one.
class Users::GoogleSignUpsController < ApplicationController
  include RecentSignIn
  public_page!
  impersonation :blocked
  layout "marketing"
  rate_limit to: 10, within: 10.minutes, only: :create, by: -> { request.remote_ip },
             with: -> { redirect_to new_user_session_path, alert: "Too many tries. Wait a few minutes and try again." }
  before_action :load_pending

  def new
    @user = User.new(email: @google.email, first_name: @google.first_name, last_name: @google.last_name)
  end

  def create
    # Taken while they read the terms: start again, so the new account isn't a duplicate.
    return start_again if User.exists?(email: @google.email) || User.exists?(google_uid: @google.uid)

    @user = User.new(params.require(:user).permit(:first_name, :last_name, :terms_of_service)
                           .merge(email: @google.email, confirmed_at: Time.current, google_uid: @google.uid, google_linked_at: Time.current))
    @user.new_record_from_sign_up = true
    @user.legal_acceptance_context = LegalAcceptance.context(request, "google_signup")
    @user.assign_random_password
    @user.skip_confirmation_notification!
    return render(:new, status: :unprocessable_content) unless @user.save

    options = session.delete(:google_pending_options) || {}
    session.delete(:google_pending_sign_up)
    @user.remember_me = options["remember_me"] == "1"
    sign_in(:user, @user)
    mark_signed_in_with_google!
    Analytics.track("Sign-up Completed", request:) # MKT-04
    token = options["invitation"]
    redirect_to(token.present? ? invitation_path(token) : new_admin_business_path)
  rescue ActiveRecord::RecordNotUnique
    start_again
  end

  private

  def load_pending
    @google = GoogleSignIn::Identity.from_session(session[:google_pending_sign_up])
    start_again unless @google && GoogleSignIn.enabled?
  end

  def start_again
    session.delete(:google_pending_sign_up)
    redirect_to new_user_session_path, alert: "That took a while, or the email now has an account. Continue with Google again."
  end
end
