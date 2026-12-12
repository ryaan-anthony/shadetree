class Users::SessionsController < Devise::SessionsController
  # OPS-03: what support may do while viewing as a member
  impersonation :blocked # signing out ends the impersonation first (ImpersonationSupport)
  layout "marketing"
  rate_limit to: 20, within: 10.minutes, only: :create, with: -> { redirect_to new_user_session_path, alert: t("devise.sessions.new.too_many") }
  # Devise skips authenticate_user! inside its own controllers unless forced.
  prepend_before_action -> { authenticate_user!(force: true) }, only: :destroy_others

  # POST /users/sign_out_everywhere — ends every other session and remember-me cookie,
  # keeping this one.
  def destroy_others
    current_user.sign_out_everywhere!(except: current_user_session)
    bypass_sign_in(current_user)
    redirect_to edit_user_registration_path, notice: "Signed out of all other browsers."
  end

  # The address just confirmed is filled in, once (ConfirmationsController).
  def new
    confirmed = session.delete(:confirmed_email)
    super { |user| user.email = confirmed if confirmed && user.email.blank? }
  end

  protected

  # PLT-24: "Signed in successfully." shows in the app, which is English until phase 2.
  def set_flash_message(key, kind, options = {})
    return super unless kind.to_s.in?(%w[signed_in signed_out already_signed_out already_authenticated])

    I18n.with_locale(I18n.default_locale) { super }
  end

  def after_sign_in_path_for(resource)
    session.delete(:confirmed_email) # never carried into anyone's session
    stored_location_for(resource) || (resource.has_business? ? admin_root_path : new_admin_business_path)
  end
end
