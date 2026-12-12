require "test_helper"

class Users::AccountTest < ActionDispatch::IntegrationTest
  test "password reset works end to end and the token expires" do
    user = users(:one)
    assert_emails(1) { post user_password_path, params: { user: { email: user.email } } }
    token = ActionMailer::Base.deliveries.last.body.encoded[/reset_password_token=([^"&\s<]+)/, 1]
    assert token

    put user_password_path, params: { user: { reset_password_token: token, password: "brand new phrase", password_confirmation: "brand new phrase" } }
    assert user.reload.valid_password?("brand new phrase")
    delete destroy_user_session_path # a successful reset signs you in

    user2 = users(:two)
    raw = user2.send_reset_password_instructions
    travel Devise.reset_password_within + 1.minute do
      put user_password_path, params: { user: { reset_password_token: raw, password: "another phrase!", password_confirmation: "another phrase!" } }
      assert_response :unprocessable_entity
      assert_not user2.reload.valid_password?("another phrase!")
    end
  end

  def reset_password(user)
    put user_password_path, params: { user: { reset_password_token: user.send_reset_password_instructions, password: "brand new phrase", password_confirmation: "brand new phrase" } }
  end

  test "Save password and sign in lands in the app: Home, or business setup without one (#647)" do
    reset_password(users(:one))
    assert_redirected_to admin_root_path
    delete destroy_user_session_path

    loner = User.create!(email: "loner@example.com", password: "password123", confirmed_at: Time.current)
    reset_password(loner)
    assert_redirected_to new_admin_business_path
  end

  test "a reset goes back to the app page that asked for sign-in, never a marketing page (#647)" do
    get admin_quotes_path
    assert_redirected_to new_user_session_path
    reset_password(users(:one))
    assert_redirected_to admin_quotes_path

    %w[/admin /admin/quotes?status=sent /invitations/abc /users/edit].each { assert_match Users::PasswordsController::APP_PATHS, _1 }
    %w[/ /pricing /es /es/pricing /administrator /help/x //evil.example.com/admin].each { assert_no_match Users::PasswordsController::APP_PATHS, _1 }
  end

  test "the reset page has a Show password box for both fields" do
    get edit_user_password_path(reset_password_token: users(:one).send_reset_password_instructions)
    assert_select "form[data-controller~='password-visibility']" do
      assert_select "[data-password-visibility-target=input]", 2
      assert_select "[data-password-visibility-target=box][hidden] input#show-password"
    end
  end

  test "reset requests don't reveal whether an account exists" do
    post user_password_path, params: { user: { email: users(:one).email } }
    assert_redirected_to sent_user_password_path
    known = response.body
    post user_password_path, params: { user: { email: "nobody@example.com" } }
    assert_redirected_to sent_user_password_path
    assert_equal known, response.body
    assert_nil flash[:notice], "said on the page, not in a toast (#647)"
    follow_redirect!
    assert_select "h1", "Check your email"
    assert_select "#reset-sent [role=status]", /If there's a Shadetree account for that address/
  end

  test "resend confirmation doesn't reveal accounts when signed out" do
    post resend_users_confirmation_path, params: { email: users(:unconfirmed).email }
    known = flash[:notice]
    post resend_users_confirmation_path, params: { email: "nobody@example.com" }
    assert_equal known, flash[:notice]
  end

  test "signed-in unconfirmed users can resend their own link" do
    sign_in users(:unconfirmed)
    assert_emails(1) { post resend_users_confirmation_path }
    assert_match users(:unconfirmed).email, flash[:notice]
  end

  test "sign out of all other devices keeps this session and kills the others" do
    user = users(:one)
    other = open_session
    other.post user_session_path, params: { user: { email: user.email, password: "password123", remember_me: "1" } }
    other.get admin_root_path
    assert_equal 200, other.response.status

    sign_in user
    post sign_out_everywhere_path
    assert_redirected_to edit_user_registration_path

    get admin_root_path
    assert_response :success
    other.get admin_root_path
    assert_equal 302, other.response.status
    assert_match new_user_session_path, other.response.location
  end

  test "sign out everywhere needs a signed-in user" do
    post sign_out_everywhere_path
    assert_redirected_to new_user_session_path
  end

  test "changing the profile needs the current password" do
    sign_in users(:one)
    put user_registration_path, params: { user: { first_name: "Johnny", current_password: "nope" } }
    assert_response :unprocessable_entity
    put user_registration_path, params: { user: { first_name: "Johnny", current_password: "password123" } }
    assert_equal "Johnny", users(:one).reload.first_name
  end

  test "a bad confirmation link explains itself" do
    get user_confirmation_path(confirmation_token: "nope")
    assert_select ".banner-danger", /confirmation link didn't work/
  end

  test "a bad unlock link explains itself" do
    get user_unlock_path(unlock_token: "nope")
    assert_select ".banner-danger", /unlock link didn't work/
  end
end
