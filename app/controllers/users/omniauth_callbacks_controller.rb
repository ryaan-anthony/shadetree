# ACC-10: where Google sends people back. The button's form carries what they were doing in its
# address (OmniAuth keeps the request's query): `intent` is "link" (account page), "reauth"
# (confirming it's you) or nothing (sign in or sign up); `invitation` is an invitation's token;
# `remember_me` is "Keep me signed in".
#
# Signing in: the Google account's own link first; else an account with that email links (when
# Google is the address's authority) or asks for its password first (Users::GoogleLinksController);
# else a new account is finished with the terms (Users::GoogleSignUpsController).
class Users::OmniauthCallbacksController < Devise::OmniauthCallbacksController
  include RecentSignIn
  public_page!
  impersonation :blocked # signing in, linking or confirming it's you would give lasting access
  layout "marketing"
  rate_limit to: 20, within: 10.minutes, by: -> { request.remote_ip },
             with: -> { redirect_to new_user_session_path, alert: "Too many sign-in attempts. Try again in a few minutes." }

  def google_oauth2
    return redirect_to(new_user_session_path, alert: "Sign in with Google isn't available.") unless GoogleSignIn.enabled?

    @google = GoogleSignIn::Identity.from_auth(request.env["omniauth.auth"])
    @options = request.env["omniauth.params"].is_a?(Hash) ? request.env["omniauth.params"] : {}
    return refuse("Google didn't confirm that email address, so it can't be used to sign in. Choose another Google account, or sign in with your password.") unless @google.verified?

    case @options["intent"]
    when "link" then link_to_signed_in_account
    when "reauth" then confirm_it_is_you
    else sign_in_or_up
    end
  end

  rescue_from ActiveRecord::RecordNotUnique do
    refuse("That Google account is already linked to another Shadetree account.")
  end

  # Cancelled on Google's page, or Google refused. PLT-24: started from a Spanish page (OmniAuth's
  # origin, the page the button was on), it goes back to the Spanish sign-in, in Spanish.
  def failure
    return redirect_to(edit_user_registration_path, alert: t("users.omniauth_callbacks.failure")) if user_signed_in?

    locale = :es if URI.parse(request.env["omniauth.origin"].to_s).path.to_s.start_with?("/es/")
    I18n.with_locale(locale || I18n.default_locale) do
      redirect_to new_user_session_path(locale:), alert: t("users.omniauth_callbacks.failure")
    end
  rescue URI::InvalidURIError
    redirect_to new_user_session_path, alert: t("users.omniauth_callbacks.failure")
  end

  private

  def sign_in_or_up
    invitation = pending_invitation
    if invitation && !invitation.email.casecmp?(@google.email)
      return redirect_to(invitation_path(@options["invitation"]),
                         alert: "This invitation is for #{invitation.email}. Choose the Google account for that address, or ask for an invitation to #{@google.email}.")
    end

    if (user = User.find_by(google_uid: @google.uid))
      complete_sign_in(user)
    elsif (user = User.find_by(email: @google.email))
      if user.google_linked?
        refuse("#{@google.email} is linked to a different Google account. Sign in with your password, or with that Google account.")
      elsif @google.authoritative?
        user.link_google!(@google)
        complete_sign_in(user, notice: "Signed in. Google sign-in is now on for your account.")
      # (a race with another link of the same Google account is caught below)
      else
        session[:google_pending_link] = @google.to_session
        session[:google_pending_options] = @options.slice("invitation", "remember_me")
        redirect_to google_link_path
      end
    else
      session[:google_pending_sign_up] = @google.to_session
      session[:google_pending_options] = @options.slice("invitation", "remember_me")
      redirect_to new_google_sign_up_path
    end
  end

  # From the account page: links the Google account to the signed-in account, which has just
  # confirmed it's them (Users::GoogleAccountsController starts this only then).
  def link_to_signed_in_account
    return redirect_to(new_user_session_path) unless user_signed_in?
    return redirect_to(new_recent_sign_in_path) unless recent_sign_in?

    back = edit_user_registration_path(anchor: "google")
    # Linking here never confirms an account (only Google sign-in on the address itself does).
    return redirect_to(back, alert: "Confirm your email first, then connect Google.") unless current_user.confirmed?
    return redirect_to(back, alert: "Remove the Google account that's linked now, then connect another.") if current_user.google_linked? && current_user.google_uid != @google.uid
    if User.where.not(id: current_user.id).exists?(google_uid: @google.uid)
      return redirect_to(back, alert: "That Google account is already linked to another Shadetree account.")
    end

    current_user.link_google!(@google)
    redirect_to back, notice: "Google sign-in is on. You can sign in with #{@google.email}."
  rescue ActiveRecord::RecordNotUnique
    redirect_to edit_user_registration_path(anchor: "google"), alert: "That Google account is already linked to another Shadetree account."
  end

  # Confirming it's you with Google (accounts without a password, or by choice).
  def confirm_it_is_you
    return redirect_to(new_user_session_path) unless user_signed_in?
    unless current_user.google_uid == @google.uid
      return redirect_to(new_recent_sign_in_path, alert: "That's not the Google account linked to your Shadetree account.")
    end

    stamp_recent_sign_in!
    redirect_to safe_return_to(session.delete(:recent_sign_in_return_to))
  end

  def complete_sign_in(user, notice: nil)
    user.unlock_access! if user.access_locked? # failed passwords don't block Google (ACC-10)
    user.remember_me = @options["remember_me"] == "1"
    sign_in(:user, user)
    mark_signed_in_with_google!
    if (token = pending_invitation && @options["invitation"])
      redirect_to invitation_path(token), notice: notice
    else
      redirect_to after_sign_in_path_for(user), notice: notice
    end
  end

  def pending_invitation
    token = @options["invitation"]
    return unless token.is_a?(String) && token.present?

    invitation = Invitation.find_by_token(token)
    invitation if invitation&.pending?
  end

  def refuse(message)
    back = user_signed_in? ? edit_user_registration_path : new_user_session_path
    redirect_to back, alert: message
  end

  def safe_return_to(path)
    path.is_a?(String) && path.start_with?("/users/") && !path.start_with?("//") ? path : edit_user_registration_path
  end

  def after_sign_in_path_for(resource)
    stored_location_for(resource) || (resource.has_business? ? admin_root_path : new_admin_business_path)
  end
end
