# ACC-10: an address Google isn't the authority for (not Gmail, not a work Google account on its
# own domain) already has an account. Google checked that address once, so before linking, the
# person proves the account is theirs: its password, or a link emailed to it (opened in this
# browser, within LINK_FOR). Failed passwords count toward the account's lockout.
class Users::GoogleLinksController < ApplicationController
  include RecentSignIn
  public_page!
  impersonation :blocked
  layout "marketing"
  LINK_FOR = 30.minutes
  rate_limit to: 10, within: 10.minutes, only: %i[create email confirm], by: -> { request.remote_ip },
             with: -> { redirect_to google_link_path, alert: "Too many tries. Wait a few minutes and try again." }
  before_action :load_pending

  def show; end

  def create
    unless @user.valid_for_authentication? { @user.valid_password?(params[:password].to_s) }
      flash.now[:alert] = @user.access_locked? ? "Too many wrong passwords: the account is locked for a while. Use the emailed link instead." : "That password didn't match."
      return render(:show, status: :unprocessable_content)
    end

    link_and_sign_in
  end

  def email
    token = @user.signed_id(purpose: purpose, expires_in: LINK_FOR)
    AccountMailer.with(user: @user, url: confirm_google_link_url(token:)).google_link_confirmation.deliver_later
    redirect_to google_link_path, notice: "We've emailed a link to #{@user.email}. Open it in this browser within 30 minutes."
  end

  def confirm
    if User.find_signed(params[:token].to_s, purpose: purpose) == @user
      link_and_sign_in
    else
      redirect_to google_link_path, alert: "That link has expired or isn't for this sign-in. Send a new one."
    end
  end

  private

  def load_pending
    @google = GoogleSignIn::Identity.from_session(session[:google_pending_link])
    @user = User.find_by(email: @google.email) if @google
    return if @user && !@user.google_linked? && !@user.deleted? && GoogleSignIn.enabled?

    session.delete(:google_pending_link)
    redirect_to new_user_session_path, alert: "That took a while. Continue with Google again, or sign in with your password."
  end

  # Ties the emailed link to this Google account and this account's password, so it can't link
  # another Google account, and stops working once the password changes (as a digest: the link
  # shows neither).
  def purpose = "google-link:#{OpenSSL::Digest::SHA256.hexdigest("#{@google.uid}:#{@user.encrypted_password}")}"

  def link_and_sign_in
    options = session.delete(:google_pending_options) || {}
    session.delete(:google_pending_link)
    begin
      @user.link_google!(@google)
    rescue ActiveRecord::RecordNotUnique
      return redirect_to(new_user_session_path, alert: "That Google account is already linked to another Shadetree account.")
    end
    @user.unlock_access! if @user.access_locked?
    @user.remember_me = options["remember_me"] == "1"
    sign_in(:user, @user)
    mark_signed_in_with_google!
    token = options["invitation"]
    destination = token.present? ? invitation_path(token) : (stored_location_for(:user) || (@user.has_business? ? admin_root_path : new_admin_business_path))
    redirect_to destination, notice: "Signed in. Google sign-in is now on for your account."
  end
end
