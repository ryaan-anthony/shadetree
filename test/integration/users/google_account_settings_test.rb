require "test_helper"

# ACC-10: Google sign-in on the account page, Google-only accounts, and the operator console.
class Users::GoogleAccountSettingsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
  end

  def google_only!(user = @user, uid: "g-only")
    user.assign_random_password
    user.save!(validate: false)
    user.update_columns(google_uid: uid, google_linked_at: Time.current)
    user
  end

  test "a linked account shows when it was linked, as a date, not as markup" do
    @user.update_columns(google_uid: "g-linked", google_linked_at: Time.utc(2026, 12, 9, 15))
    sign_in @user
    with_google_sign_in do
      get edit_user_registration_path
      assert_select "#google p", text: /You can sign in with Google \(linked Dec 9, 2026\)\./
      assert_select "#google time[datetime='2026-12-09']"
      assert_no_match "&lt;time", response.body
    end
  end

  test "the account page offers Connect Google only with the settings" do
    sign_in @user
    get edit_user_registration_path
    assert_select "#google", count: 0
    with_google_sign_in do
      get edit_user_registration_path
      assert_select "#google form[action^='/users/auth/google_oauth2?intent=link'] button", text: /Connect Google/
    end
  end

  test "connecting needs a recent sign-in, then links the Google account" do
    with_google_sign_in do
      sign_in @user
      get edit_user_registration_path
      travel 11.minutes do
        get edit_user_registration_path
        assert_select "#google a[href^='#{new_recent_sign_in_path}']", text: "Connect Google"
        mock_google(email: "elsewhere@gmail.com", uid: "g-link")
        continue_with_google(intent: "link")
        assert_redirected_to new_recent_sign_in_path
        assert_nil @user.reload.google_uid

        post recent_sign_in_path, params: { password: "password123" }
        continue_with_google(intent: "link")
        assert_redirected_to edit_user_registration_path(anchor: "google")
        assert_equal "g-link", @user.reload.google_uid
      end
    end
  end

  test "a Google account linked to someone else can't be connected" do
    users(:two).update_columns(google_uid: "g-taken")
    with_google_sign_in do
      sign_in @user
      get edit_user_registration_path
      mock_google(email: "x@gmail.com", uid: "g-taken")
      continue_with_google(intent: "link")
      assert_match "already linked to another", flash[:alert]
      assert_nil @user.reload.google_uid
    end
  end

  test "an account that hasn't confirmed its email can't connect Google from the account page" do
    @user.update_columns(confirmed_at: nil)
    with_google_sign_in do
      sign_in @user
      get edit_user_registration_path
      mock_google(email: "elsewhere@gmail.com", uid: "g-unconfirmed")
      continue_with_google(intent: "link")
      assert_match "Confirm your email first", flash[:alert]
      @user.reload
      assert_nil @user.google_uid
      assert_not @user.confirmed?
      assert @user.valid_password?("password123"), "the password is kept"
    end
  end

  test "connecting a second Google account doesn't replace the one that's linked" do
    @user.update_columns(google_uid: "g-first", google_linked_at: Time.current)
    with_google_sign_in do
      sign_in @user
      get edit_user_registration_path
      mock_google(email: "second@gmail.com", uid: "g-second")
      continue_with_google(intent: "link")
      assert_match "Remove the Google account", flash[:alert]
      assert_equal "g-first", @user.reload.google_uid
    end
  end

  test "an account with a password changes it in the Password section, not with Google" do
    @user.update_columns(google_uid: "g-pw", google_linked_at: Time.current)
    with_google_sign_in do
      sign_in @user
      patch google_account_password_path, params: { password: "a-new-password", password_confirmation: "a-new-password" }
      assert_match "Password section", flash[:alert]
      assert @user.reload.valid_password?("password123")
    end
  end

  test "a Google-only account sets a password after confirming with Google, and only then can remove Google" do
    google_only!
    with_google_sign_in do
      sign_in @user
      get edit_user_registration_path
      travel 11.minutes do
        delete google_account_path
        assert_redirected_to new_recent_sign_in_path
        mock_google(email: @user.email, uid: "g-only")
        continue_with_google(intent: "reauth")
        assert_redirected_to edit_user_registration_path(anchor: "google")

        delete google_account_path
        assert_match "Set a password first", flash[:alert]
        assert @user.reload.google_linked?

        patch google_account_password_path, params: { password: "a-new-password", password_confirmation: "a-new-password" }
        assert @user.reload.password_set?
        assert @user.valid_password?("a-new-password")

        delete google_account_path
        assert_not @user.reload.google_linked?
      end
    end
  end

  test "confirming with the wrong Google account doesn't count" do
    google_only!
    with_google_sign_in do
      sign_in @user
      get edit_user_registration_path
      travel 11.minutes do
        mock_google(email: "other@gmail.com", uid: "g-other")
        continue_with_google(intent: "reauth")
        assert_redirected_to new_recent_sign_in_path
        patch google_account_password_path, params: { password: "a-new-password", password_confirmation: "a-new-password" }
        assert_redirected_to new_recent_sign_in_path
        assert_not @user.reload.password_set?
      end
    end
  end

  test "a password reset by email gives a Google-only account its own password" do
    google_only!
    token = @user.send(:set_reset_password_token)
    put user_password_path, params: { user: { reset_password_token: token, password: "reset-password", password_confirmation: "reset-password" } }
    assert @user.reload.password_set?
  end

  test "a Google-only account changes its email and deletes itself with a recent sign-in, not a password" do
    google_only!
    with_google_sign_in do
      sign_in @user
      get edit_user_registration_path
      assert_select "input[name='user[current_password]']", count: 0
      put user_registration_path, params: { user: { first_name: "Renamed", email: @user.email } }
      assert_equal "Renamed", @user.reload.first_name

      travel 11.minutes do
        delete user_registration_path
        assert_redirected_to new_recent_sign_in_path
        assert_not @user.reload.deleted?
        mock_google(email: @user.email, uid: "g-only")
        continue_with_google(intent: "reauth")
        delete user_registration_path
      end
      assert @user.reload.deleted?
      assert_nil @user.google_uid, "a deleted account can't be signed back in to with Google"
    end
  end

  test "deleting an account with a password removes its Google link" do
    user = User.create!(email: "solo@gmail.com", password: "password123", first_name: "Solo", confirmed_at: Time.current, google_uid: "g-pw")
    sign_in user
    delete user_registration_path, params: { current_password: "password123" }
    assert user.reload.deleted?
    assert_nil User.find_by(google_uid: "g-pw")
  end

  test "the operator console still needs the password after a Google sign-in" do
    operator = sign_in_operator # sets up two-factor
    delete destroy_user_session_path
    @user.update_columns(google_uid: "g-op")
    with_google_sign_in do
      mock_google(email: @user.email, uid: "g-op")
      continue_with_google
      get ops_root_path
      assert_redirected_to new_ops_two_factor_verification_path
      follow_redirect!
      assert_select "input[name=password]"

      step = [ Time.current.to_i / Totp::STEP, operator.reload.otp_last_step.to_i + 1 ].max # each code works once
      post ops_two_factor_verification_path, params: { code: Totp.code(operator.reload.otp_secret, step) }
      assert_response :unprocessable_content
      assert_select "[role=alert]", text: /password didn't match/

      post ops_two_factor_verification_path, params: { code: Totp.code(operator.reload.otp_secret, step), password: "password123" } # not used up above
      assert_redirected_to ops_root_path
    end
  end

  test "after Keep me signed in brings a Google sign-in back, the operator console still needs the password" do
    operator = sign_in_operator
    delete destroy_user_session_path
    @user.update_columns(google_uid: "g-op")
    with_google_sign_in do
      mock_google(email: @user.email, uid: "g-op")
      continue_with_google(remember_me: "1")
      cookies.delete("_shadetree_session") # the browser closed; only the remember cookie is left
      get ops_root_path # straight to the console: remember-me brings the same browser session back
      assert_redirected_to new_ops_two_factor_verification_path
      follow_redirect!
      assert_select "input[name=password]"

      step = [ Time.current.to_i / Totp::STEP, operator.reload.otp_last_step.to_i + 1 ].max
      post ops_two_factor_verification_path, params: { code: Totp.code(operator.reload.otp_secret, step) }
      assert_response :unprocessable_content
    end
  end
end
