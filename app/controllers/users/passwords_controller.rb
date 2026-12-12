class Users::PasswordsController < Devise::PasswordsController
  public_page! # the reset link in the email: whoever follows it usually can't sign in (#378)
  # OPS-03: what support may do while viewing as a member
  impersonation :blocked # account settings
  layout "marketing"
  rate_limit to: 5, within: 10.minutes, only: :create, with: -> { redirect_to new_user_password_path, alert: t("devise.passwords.new.too_many") }

  # #647: "check your email" is said on the page it leads to, not only in a toast that fades.
  def create
    super
    flash.delete(:notice) if response.redirect?
  end

  def sent; end

  # A reset signs out every browser (Devise checks the password's salt); end their sessions in
  # the list too, before this browser is signed in (ACC-06).
  def update
    super do |user|
      user.user_sessions.active.update_all(revoked_at: Time.current) if user.errors.empty?
    end
  end

  protected

  # Paths a reset may go back to: the app, a team invitation and the account page. Anything else
  # stored (a marketing page) is dropped, so "Save password and sign in" lands in the app (#647).
  APP_PATHS = %r{\A/(admin|invitations|users/edit)(/|\?|\z)}

  def after_resetting_password_path_for(resource)
    return new_session_path(resource_name) unless sign_in_after_reset_password?

    stored = stored_location_for(resource)
    return stored if stored&.match?(APP_PATHS)

    resource.has_business? ? admin_root_path : new_admin_business_path
  end

  def after_sending_reset_password_instructions_path_for(_resource_name) = sent_user_password_path
end
