# ACC-10 (RecentSignIn): a sign-in proves it's the person just now, unless it came back through
# "Keep me signed in". Tracked sessions only, like config/initializers/user_sessions.rb.
Rails.application.config.after_initialize do
  Warden::Manager.after_set_user except: :fetch do |_user, auth, opts|
    next unless opts[:scope] == :user && opts[:store] != false
    next if opts[:event] == :authentication && auth.winning_strategy.is_a?(Devise::Strategies::Rememberable)

    auth.session(:user)["recent_at"] = Time.current.to_i
  end
end
