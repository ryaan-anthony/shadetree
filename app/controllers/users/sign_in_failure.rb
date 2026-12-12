# #647: Devise's failure app, plus one rule. A locked account's sign-in says "Too many attempts.
# We've emailed you a link to unlock it" (User#unauthenticated_message). So that the message
# can't be used to find out which addresses have accounts, an address with no account says the
# same once it has failed as often as locks an account (Devise.maximum_attempts), for as long as
# a lock lasts (Devise.unlock_in).
class Users::SignInFailure < Devise::FailureApp
  def warden_message
    message = super
    return message unless message == :invalid && scope == :user && unknown_address_locked?

    :locked
  end

  private

  def unknown_address_locked?
    email = params.dig(:user, :email)
    return false unless email.is_a?(String) && email.strip.present?
    return false if User.find_for_authentication(email:) # Devise counts real accounts' failures

    key = "sign-in-failures:#{Digest::SHA256.hexdigest(email.strip.downcase)}"
    @unknown_failures ||= Rails.cache.increment(key, 1, expires_in: Devise.unlock_in).to_i
    @unknown_failures >= Devise.maximum_attempts
  end
end
