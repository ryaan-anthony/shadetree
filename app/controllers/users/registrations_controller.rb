class Users::RegistrationsController < Devise::RegistrationsController
  include RecentSignIn # ACC-10: a Google-only account confirms it's them instead of a password
  public_page! only: %i[new create] # sign-up; the account page still needs a live session (#378)
  # OPS-03: what support may do while viewing as a member
  impersonation :read_only, only: %i[edit] # the account page, without its sign-ins
  impersonation :blocked # password, email, deleting the account
  layout -> { %w[edit update].include?(action_name) ? "application" : "marketing" } # the account page is for signed-in people
  before_action :configure_sign_up_params, only: :create
  before_action :configure_account_update_params, only: :update
  rate_limit to: 5, within: 10.minutes, only: :destroy, by: -> { current_user&.id || request.remote_ip },
             with: -> { redirect_to edit_user_registration_path(anchor: "delete-account"), alert: "Too many tries. Wait a few minutes and try again." }
  before_action :guard_sign_up, only: :create
  before_action :confirm_google_only_account, only: %i[update destroy]
  SIGN_UPS_PER_IP = { limit: 10, within: 10.minutes }.freeze

  # A new password signs out every other browser (Devise checks the password's salt); their
  # sessions are ended in the list too (ACC-06).
  def update
    super do |user|
      user.user_sessions.active.where.not(id: current_user_session&.id).update_all(revoked_at: Time.current) if user.errors.empty? && user.saved_change_to_encrypted_password?
    end
  end

  # ACC-06: deleting your own account, with your password. Blocked while you're the only Owner
  # of a business others depend on.
  def destroy
    if resource.password_set? && !resource.valid_password?(params[:current_password].to_s)
      return redirect_to(edit_user_registration_path(anchor: "delete-account"), alert: "That password didn't match. Your account wasn't deleted.")
    end

    email, first_name = resource.email, resource.first_name
    unless resource.delete_account!
      return redirect_to(edit_user_registration_path(anchor: "delete-account"), alert: "Your account wasn't deleted: you're the only Owner of a business others depend on.")
    end

    AccountMailer.with(email:, first_name:).deleted.deliver_later
    sign_out(resource_name)
    redirect_to root_path, notice: "Your account is deleted. We've sent a confirmation to #{email}."
  end

  protected

  # ACC-10: an account without its own password (Google-only) can't give one: it confirms it's
  # them with Google first, then saves without the current password.
  def confirm_google_only_account
    return if current_user.password_set?

    anchor = action_name == "destroy" ? "delete-account" : nil
    require_recent_sign_in(edit_user_registration_path(anchor:))
  end

  def update_resource(resource, params)
    return super if resource.password_set?

    resource.update_without_password(params.except(:current_password, :password, :password_confirmation))
  end

  # PLT-13 (AbuseProtection): bots that fill the hidden field get the home page and no account;
  # a form sent too fast, from elsewhere, or too often from one address comes back filled in.
  def guard_sign_up
    return redirect_to(root_path) if honeypot_filled?

    kind = form_guard_problem("sign-up")
    problem = t(kind == :expired ? ".expired" : ".try_again") if kind # PLT-24: in the page's language
    problem ||= t(".too_many") if too_many_attempts?("sign-up", **SIGN_UPS_PER_IP)
    return unless problem

    build_resource(sign_up_params)
    resource.errors.add(:base, problem)
    clean_up_passwords(resource)
    render :new, status: :unprocessable_content
  end

  def build_resource(hash = {})
    super
    resource.new_record_from_sign_up = true if action_name == "create"
    resource.legal_acceptance_context = LegalAcceptance.context(request, "signup_form") if action_name == "create"
    # PLT-24: signing up from /es saves Spanish as the person's language (and, through them, their
    # business's: Admin::BusinessesController#create). From English pages it stays unset, so the
    # person follows their business's language.
    resource.locale = I18n.locale.to_s if action_name == "create" && I18n.locale != I18n.default_locale
    # MKT-01: the home page's "Start free" box passes the email along.
    resource.email = params[:email].to_s.strip.first(254) if action_name == "new" && params[:email].is_a?(String)
  end

  # PLT-24: after signing up the person is in the staff app, which is English until phase 2, so
  # Devise's "Welcome!" is too.
  def set_flash_message(key, kind, options = {})
    I18n.with_locale(I18n.default_locale) { super }
  end

  # Unconfirmed users are signed in straight away and go on to set up their business.
  def after_sign_up_path_for(_resource)
    Analytics.track("Sign-up Completed", request:) # MKT-04
    new_admin_business_path
  end

  def after_inactive_sign_up_path_for(resource)
    Analytics.track("Sign-up Completed", request:)
    awaiting_confirmation_users_confirmation_path(email: resource.email)
  end

  # #485: a never-confirmed address is replaced at once (User#restart_confirmation).
  def set_flash_message_for_update(resource, prev_unconfirmed_email)
    return super unless resource.saved_change_to_email? && !resource.confirmed?

    flash[:notice] = "Saved. We've sent a new link to #{resource.email}: open it to confirm your email."
  end

  def after_update_path_for(_resource)
    edit_user_registration_path
  end

  def configure_sign_up_params
    devise_parameter_sanitizer.permit(:sign_up, keys: [ :first_name, :last_name, :terms_of_service ])
  end

  def configure_account_update_params
    devise_parameter_sanitizer.permit(:account_update, keys: [ :first_name, :last_name ])
  end
end
