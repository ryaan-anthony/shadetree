# ACC-10: Sign in with Google in integration tests. OmniAuth's test mode answers for Google: the
# button's POST goes straight to the callback with the identity given to mock_google.
module GoogleSignInHelpers
  def with_google_sign_in
    saved = ENV.values_at("GOOGLE_CLIENT_ID", "GOOGLE_CLIENT_SECRET")
    ENV["GOOGLE_CLIENT_ID"], ENV["GOOGLE_CLIENT_SECRET"] = "client-id", "client-secret"
    OmniAuth.config.test_mode = true
    yield
  ensure
    OmniAuth.config.test_mode = false
    OmniAuth.config.mock_auth[:google_oauth2] = nil
    %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET].zip(saved).each { |name, value| value ? ENV[name] = value : ENV.delete(name) }
  end

  def mock_google(email:, uid: "google-#{email}", verified: true, hd: nil, first: "Gina", last: "Green")
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid:,
      info: { email:, first_name: first, last_name: last, name: [ first, last ].compact.join(" ") },
      extra: { raw_info: { "email_verified" => verified, "hd" => hd }.compact }
    )
  end

  # Presses "Continue with Google" (with the button's query) and follows Google's answer back.
  def continue_with_google(**query)
    post user_google_oauth2_omniauth_authorize_path(**query)
    follow_redirect! # to the callback (OmniAuth's test mode)
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) { include GoogleSignInHelpers }
