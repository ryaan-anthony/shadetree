# ACC-10: Sign in with Google. On only when GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET are set (the
# OAuth client in Google Cloud; its redirect address is /users/auth/google_oauth2/callback on the
# public host). Shadetree asks Google for name and email only.
module GoogleSignIn
  # Google is the authority for these addresses: it runs the mailbox, so "verified" stays true.
  GOOGLE_MAIL_DOMAINS = %w[gmail.com googlemail.com].freeze
  # How long a half-finished Google sign-up or link waits in the session.
  PENDING_FOR = 15.minutes

  def self.enabled? = ENV["GOOGLE_CLIENT_ID"].present? && ENV["GOOGLE_CLIENT_SECRET"].present?

  # What Shadetree keeps from Google's answer: the account's stable id ("sub", never the email),
  # the email and whether Google verified it, the name, and the work domain ("hd") when the
  # Google account belongs to one.
  Identity = Data.define(:uid, :email, :email_verified, :first_name, :last_name, :hosted_domain) do
    def self.from_auth(auth)
      info = auth.info
      raw = auth.extra&.raw_info || {}
      new(uid: auth.uid.to_s, email: info.email.to_s.strip.downcase,
          email_verified: [ true, "true" ].include?(raw["email_verified"]),
          first_name: info.first_name.to_s.strip.first(100).presence,
          last_name: info.last_name.to_s.strip.first(100).presence,
          hosted_domain: raw["hd"].to_s.strip.downcase.presence)
    end

    def verified? = uid.present? && email.include?("@") && email_verified

    def domain = email.split("@").last

    # Gmail, or a work Google account on the address's own domain. For any other address, Google
    # checked it once and never again: the mailbox may have changed hands since, so linking to an
    # existing account needs that account's password or an emailed link first (ACC-10).
    def authoritative? = GOOGLE_MAIL_DOMAINS.include?(domain) || hosted_domain == domain

    def to_session = to_h.transform_keys(&:to_s).merge("at" => Time.current.to_i)

    def self.from_session(hash)
      return unless hash.is_a?(Hash) && hash["at"].to_i > PENDING_FOR.ago.to_i

      new(**hash.except("at").transform_keys(&:to_sym))
    rescue ArgumentError
      nil
    end
  end
end
