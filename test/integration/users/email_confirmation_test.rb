require "test_helper"

# ACC-01: the confirm-email banner, fixing a mistyped address (#485) and confirming while
# someone else is signed in (#512).
class Users::EmailConfirmationTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @user = users(:unconfirmed)
    BusinessUser.create!(user: @user, business: businesses(:one), role: "owner")
  end

  def confirmation_token_in(mail) = mail.body.encoded[/confirmation_token=([^"&\s<]+)/, 1]

  test "the banner names everything waiting and links to where the address can be changed" do
    sign_in @user
    get admin_root_path
    assert_select "#confirm-email-banner", /nothing goes to clients or teammates yet: no quotes, invoices, team invitations or automations/
    assert_select "#confirm-email-banner a[href='#{edit_user_registration_path(anchor: "user_email")}']", "Wrong address? Change it"
    get edit_user_registration_path
    assert_select "#user_email_help", /Not confirmed yet. If it's wrong, enter the right one/
  end

  test "#652: the banner is open the first time, then one line that opens on a tap, and open again for a new address" do
    sign_in @user
    get admin_root_path
    assert_select "#confirm-email-banner details[open]", 1
    get admin_clients_path
    assert_select "#confirm-email-banner details:not([open]) summary", /Confirm your email to start sending\./
    assert_select "#confirm-email-banner details", /nothing goes to clients or teammates yet/, "the rest is a tap away"
    put user_registration_path, params: { user: { email: "fixed@example.com", current_password: "password123" } }
    get admin_root_path
    assert_select "#confirm-email-banner details[open]", /We sent a link to fixed@example.com/
  end

  test "a never-confirmed address is replaced straight away: the new one gets a fresh link, the old one is off the account" do
    sign_in @user
    old_token = @user.confirmation_token
    perform_enqueued_jobs do
      put user_registration_path, params: { user: { email: "fixed@example.com", current_password: "password123" } }
    end
    assert_redirected_to edit_user_registration_path
    assert_equal "Saved. We've sent a new link to fixed@example.com: open it to confirm your email.", flash[:notice]
    assert_equal [ [ "fixed@example.com" ] ], ActionMailer::Base.deliveries.map(&:to), "nothing to the mistyped address"
    @user.reload
    assert_equal [ "fixed@example.com", nil ], [ @user.email, @user.unconfirmed_email ]
    assert_not @user.confirmed?

    get user_confirmation_path(confirmation_token: old_token)
    assert_select ".banner-danger", /confirmation link didn't work/
    assert_not @user.reload.confirmed?, "the link sent to the wrong address stops working"

    get admin_root_path
    assert_select "#confirm-email-banner", /We sent a link to fixed@example.com/
    perform_enqueued_jobs { post resend_users_confirmation_path }
    assert_equal "We've sent a new confirmation link to fixed@example.com.", flash[:notice]
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "fixed@example.com" ], mail.to

    get user_confirmation_path(confirmation_token: confirmation_token_in(mail))
    assert @user.reload.confirmed?
    assert_equal "fixed@example.com", @user.email
  end

  test "after a fix, the mistyped address can't reset the password" do
    sign_in @user
    put user_registration_path, params: { user: { email: "fixed@example.com", current_password: "password123" } }
    sign_out :user
    ActionMailer::Base.deliveries.clear
    perform_enqueued_jobs { post user_password_path, params: { user: { email: "unconfirmed@example.com" } } }
    assert_empty ActionMailer::Base.deliveries
    assert_nil @user.reload.reset_password_token
  end

  test "a confirmed address is reconfirmed as before, and still hears about the change" do
    user = users(:one)
    sign_in user
    perform_enqueued_jobs do
      put user_registration_path, params: { user: { email: "new-one@example.com", current_password: "password123" } }
    end
    assert_equal "Saved. We've sent a link to your new address: open it to finish the change.", flash[:notice]
    user.reload
    assert_equal [ users(:one).email, "new-one@example.com" ], [ user.email, user.unconfirmed_email ]
    assert user.confirmed?
    assert_equal [ [ user.email ], [ "new-one@example.com" ] ].sort, ActionMailer::Base.deliveries.map(&:to).sort
    get edit_user_registration_path
    assert_select "#user_email_help", "Waiting for you to confirm new-one@example.com."
  end

  test "signed out, the link confirms but signs nobody in: the sign-in page has the email filled in (owner, 2026-12-01)" do
    raw = "confirm-#{SecureRandom.hex(8)}"
    @user.update_columns(confirmation_token: raw, confirmation_sent_at: Time.current)

    get user_confirmation_path(confirmation_token: raw)
    assert @user.reload.confirmed?
    assert_redirected_to new_user_session_path
    assert_equal "Your email is confirmed. Sign in to continue.", flash[:notice]
    follow_redirect!
    assert_select "input#user_email[value='unconfirmed@example.com']:not([autofocus])"
    assert_select "input#user_password[autofocus]"
    get admin_root_path
    assert_redirected_to new_user_session_path, "still signed out"
    get new_user_session_path
    assert_select "input#user_email[value='unconfirmed@example.com']", count: 0, message: "filled in once"

    post user_session_path, params: { user: { email: @user.email, password: "password123" } }
    assert_redirected_to admin_root_path
  end

  test "the filled-in email doesn't outlive a sign-in" do
    raw = "confirm-#{SecureRandom.hex(8)}"
    @user.update_columns(confirmation_token: raw, confirmation_sent_at: Time.current)
    get user_confirmation_path(confirmation_token: raw) # the redirect isn't followed
    assert_equal @user.email, session[:confirmed_email]
    post user_session_path, params: { user: { email: users(:one).email, password: "password123" } }
    assert_nil session[:confirmed_email]
  end

  test "confirming while someone else is signed in names the address and offers to sign out (#512)" do
    raw = "confirm-#{SecureRandom.hex(8)}" # Devise keeps this token as sent
    @user.update_columns(confirmation_token: raw, confirmation_sent_at: Time.current)
    someone_else = users(:one)
    sign_in someone_else

    get user_confirmation_path(confirmation_token: raw)
    assert @user.reload.confirmed?
    assert_redirected_to admin_root_path
    follow_redirect!
    assert_select ".toast", /unconfirmed@example.com is confirmed. You're still signed in as #{Regexp.escape(someone_else.email)}/
    assert_select ".toast form[action='#{destroy_user_session_path}'] button", "Sign out"
    assert_select ".toast[data-dismiss-after-value='0']"
  end

  test "confirming while signed in as yourself is unchanged (#512)" do
    raw = "confirm-#{SecureRandom.hex(8)}" # Devise keeps this token as sent
    @user.update_columns(confirmation_token: raw, confirmation_sent_at: Time.current)
    sign_in @user

    get user_confirmation_path(confirmation_token: raw)
    assert_redirected_to admin_root_path
    assert_equal "Your email is confirmed.", flash[:notice]
    follow_redirect!
    assert_select ".toast", /Your email is confirmed/
    assert_select ".toast button", text: "Sign out", count: 0
  end
end
