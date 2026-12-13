# Launch spec 4.1: one row each time someone accepts the Terms and Privacy Policy, kept as
# evidence (which versions, when, the IP address and browser, and how: via). Rows are never changed;
# deleting an account clears the IP address and browser (User#scrub_names_left_elsewhere).
class LegalAcceptance < ApplicationRecord
  METHODS = %w[signup_form google_signup invite reacceptance].freeze

  belongs_to :user

  validates :via, inclusion: { in: METHODS }
  validates :terms_version, :privacy_version, :accepted_at, presence: true

  def readonly? = persisted?

  # Where an acceptance came from, taken from the request: { via:, ip_address:, user_agent: }.
  def self.context(request, via) = { via:, ip_address: request.remote_ip, user_agent: request.user_agent.to_s.first(500).presence }
end
