require "test_helper"

# ACC-10: Sign in with Google.
class Users::GoogleSignInTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  test "the button is hidden, and the routes refuse, without the Google settings" do
    get new_user_session_path
    assert_select "form[action^='/users/auth/google_oauth2']", count: 0

    OmniAuth.config.test_mode = true
    mock_google(email: "new@gmail.com")
    continue_with_google
    assert_redirected_to new_user_session_path
    assert_equal "Sign in with Google isn't available.", flash[:alert]
  ensure
    OmniAuth.config.test_mode = false
  end

  test "the button shows on sign-in, sign-up, and in form-action, with the settings" do
    with_google_sign_in do
      get new_user_session_path
      assert_select "form[action^='/users/auth/google_oauth2'][method=post] button", text: /Continue with Google/
      assert_match "https://accounts.google.com", response.headers["Content-Security-Policy"]
      get new_user_registration_path
      assert_select "form[action^='/users/auth/google_oauth2'] button", text: /Continue with Google/
    end
  end

  test "someone new finishes with the terms, and gets a confirmed account without a password" do
    with_google_sign_in do
      mock_google(email: "New.Person@gmail.com", first: "Nora", last: "Nash")
      continue_with_google
      assert_redirected_to new_google_sign_up_path
      follow_redirect!
      assert_select "input[name='user[first_name]'][value=Nora]"

      assert_no_difference("User.count") { post google_sign_up_path, params: { user: { first_name: "Nora", last_name: "Nash" } } }
      assert_response :unprocessable_content

      assert_no_enqueued_emails do
        assert_difference("User.count") { post google_sign_up_path, params: { user: { first_name: "Nora", last_name: "Nash", terms_of_service: "1" } } }
      end
      assert_redirected_to new_admin_business_path
      user = User.find_by!(email: "new.person@gmail.com")
      assert user.confirmed?
      assert_not user.password_set?
      assert_equal "google-New.Person@gmail.com", user.google_uid
      assert_equal LegalDocument.current_versions["privacy"], user.privacy_version
      assert user.terms_accepted_at
      get admin_root_path
      assert_response :redirect # signed in: on to creating a business
      assert_no_match "sign_in", response.location
    end
  end

  test "an email Google hasn't verified is refused, and nothing is created or linked" do
    with_google_sign_in do
      mock_google(email: users(:one).email, verified: false)
      assert_no_difference("User.count") { continue_with_google }
      assert_redirected_to new_user_session_path
      assert_match "didn't confirm that email", flash[:alert]
      assert_nil users(:one).reload.google_uid
    end
  end

  test "a Gmail address with an account links automatically and the person is emailed" do
    user = users(:one)
    user.update_columns(email: "owner@gmail.com")
    with_google_sign_in do
      mock_google(email: "owner@gmail.com", uid: "g-1")
      assert_enqueued_email_with(AccountMailer, :google_linked, params: { user: }) { continue_with_google }
      assert_equal "g-1", user.reload.google_uid
      assert user.password_set?, "the person's own password stays"
      assert_redirected_to admin_root_path
    end
  end

  test "a work Google account on the address's own domain links automatically" do
    user = users(:one)
    user.update_columns(email: "owner@acme-cleaning.test")
    with_google_sign_in do
      mock_google(email: "owner@acme-cleaning.test", uid: "g-2", hd: "acme-cleaning.test")
      continue_with_google
      assert_equal "g-2", user.reload.google_uid
    end
  end

  test "linking a never-confirmed account clears its password and sessions and confirms it" do
    user = users(:unconfirmed)
    user.update_columns(email: "taken@gmail.com")
    old_token = user.session_token
    with_google_sign_in do
      mock_google(email: "taken@gmail.com", uid: "g-3")
      continue_with_google
      user.reload
      assert user.confirmed?
      assert_not user.valid_password?("password123"), "whoever created it keeps no way in"
      assert_not user.password_set?
      assert_not_equal old_token, user.session_token
      assert_equal "g-3", user.google_uid
    end
  end

  test "another address asks for the account's password first, and wrong ones count toward the lockout" do
    user = users(:one) # user1@example.com: Google isn't its authority
    with_google_sign_in do
      mock_google(email: user.email, uid: "g-4")
      continue_with_google
      assert_redirected_to google_link_path
      assert_nil user.reload.google_uid

      post google_link_path, params: { password: "wrong" }
      assert_response :unprocessable_content
      assert_equal 1, user.reload.failed_attempts
      assert_nil user.google_uid

      post google_link_path, params: { password: "password123" }
      assert_equal "g-4", user.reload.google_uid
      assert_redirected_to admin_root_path
    end
  end

  test "or a link emailed to the account, opened in the same browser" do
    user = users(:one)
    with_google_sign_in do
      mock_google(email: user.email, uid: "g-5")
      continue_with_google
      url = nil
      assert_enqueued_emails(1) { post email_google_link_path }
      perform_enqueued_jobs
      url = ActionMailer::Base.deliveries.last.text_part.body.to_s[%r{http://\S+/users/google/link/confirm\?token=\S+}]
      assert url

      get confirm_google_link_path(token: "forged")
      assert_nil user.reload.google_uid

      get URI(url).request_uri
      assert_equal "g-5", user.reload.google_uid
    end
  end

  test "a linked account follows the Google account, not the address" do
    user = users(:one)
    user.update_columns(google_uid: "g-6", email: "changed@example.com")
    with_google_sign_in do
      mock_google(email: "old-address@gmail.com", uid: "g-6")
      continue_with_google
      assert_redirected_to admin_root_path
      assert_equal "changed@example.com", user.reload.email
    end
  end

  test "an address linked to a different Google account isn't taken over" do
    user = users(:one)
    user.update_columns(email: "owner@gmail.com", google_uid: "g-original")
    with_google_sign_in do
      mock_google(email: "owner@gmail.com", uid: "g-other")
      continue_with_google
      assert_redirected_to new_user_session_path
      assert_match "different Google account", flash[:alert]
      assert_equal "g-original", user.reload.google_uid
    end
  end

  test "a lockout from failed passwords doesn't block Google, and remember me carries over" do
    user = users(:one)
    user.update_columns(google_uid: "g-7")
    user.lock_access!(send_instructions: false)
    with_google_sign_in do
      mock_google(email: user.email, uid: "g-7")
      continue_with_google(remember_me: "1")
      assert_redirected_to admin_root_path
      assert_not user.reload.access_locked?
      assert cookies[UserSession::REMEMBER_COOKIE].present?
    end
  end

  test "cancelling on Google's page changes nothing" do
    with_google_sign_in do
      OmniAuth.config.mock_auth[:google_oauth2] = :access_denied
      silence_omniauth_logger { continue_with_google }
      follow_redirect! while response.redirect? && response.location.include?("/users/auth/")
      assert_redirected_to new_user_session_path
      assert_match "didn't finish", flash[:alert]
    end
  end

  test "an invitation needs the Google email to match, then opens the invitation signed in" do
    owner = users(:one)
    business = businesses(:one)
    business.update!(plan_overrides: { "limits" => { "team_members" => nil } })
    invitation = Tenancy.with_business(business) { Invitation.create!(business:, email: "crew@gmail.com", role: "technician", invited_by: owner) }
    with_google_sign_in do
      mock_google(email: "someone-else@gmail.com")
      continue_with_google(invitation: invitation.token)
      assert_redirected_to invitation_path(invitation.token)
      assert_match "This invitation is for crew@gmail.com", flash[:alert]
      assert_not User.exists?(email: "someone-else@gmail.com")

      mock_google(email: "crew@gmail.com")
      continue_with_google(invitation: invitation.token)
      follow_redirect!
      post google_sign_up_path, params: { user: { first_name: "Cris", terms_of_service: "1" } }
      assert_redirected_to invitation_path(invitation.token)
      follow_redirect!
      assert_select "button", text: /Accept and open/
    end
  end

  private

  def silence_omniauth_logger
    logger, OmniAuth.config.logger = OmniAuth.config.logger, Logger.new(nil)
    yield
  ensure
    OmniAuth.config.logger = logger
  end
end
