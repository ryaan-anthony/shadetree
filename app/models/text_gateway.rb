# NTF-06 (ADR 0036): where texts go out and come in. The features on top use TextMessage and
# IncomingText; only this and the adapter know which gateway it is, so a registered provider later
# is another adapter. An adapter answers:
#
#   send_text(number:, body:) => Result   inbox => [Received]   remove(ids)
#
# Settings, per environment (docs/runbooks/text-messages.md): SMS_GATEWAY_URL, SMS_GATEWAY_USERNAME,
# SMS_GATEWAY_PASSWORD, SMS_GATEWAY_FINGERPRINT and SMS_WEBHOOK_SECRET; optionally SMS_GATEWAY_MODEM
# and, outside production, SMS_ALLOWLIST. Development and tests never have a gateway.
#
# A router serves one environment at a time: each reads its whole inbox and empties it. Two that have
# the same router's settings are kept apart by the switch (on?). With a router each, the fingerprint
# names one router's certificate, so a URL copied from the other is refused before the password is sent.
module TextGateway
  # outcome: sent, retry (it certainly didn't go: try again), refused (never will), or uncertain
  # (it may have gone, so it mustn't be sent again). code is a short label, never the text or number.
  Result = Data.define(:outcome, :parts, :code) do
    def initialize(outcome:, parts: nil, code: nil) = super
  end
  # id: the gateway's own, to remove it by. key: tells it from every other text it has had.
  Received = Data.define(:id, :key, :sender, :body, :received_at)

  class Error < StandardError; end # its message is a short label only

  REQUIRED = %w[SMS_GATEWAY_URL SMS_GATEWAY_USERNAME SMS_GATEWAY_PASSWORD SMS_GATEWAY_FINGERPRINT].freeze
  SECRET_MIN_LENGTH = 32

  mattr_accessor :test_adapter # tests only

  module_function

  def adapter
    return unless on?
    return test_adapter if Rails.env.test?

    Rutos.from_env if configured?
  end

  # The operator's switch for the whole feature (Ops::TextsController). While it's off this app leaves
  # the gateway alone: nothing is sent, its inbox isn't read or emptied, its webhook isn't answered,
  # and businesses can only read the conversations they had. Off in production until someone turns it on; on elsewhere.
  def on?
    choice = PlatformSetting.get("text_messages")
    choice == "auto" ? !production? : choice == "on"
  end

  # On, with all it needs.
  def configured? = on? && set_up?

  def set_up?
    return test_adapter.present? if Rails.env.test?

    !Rails.env.development? && REQUIRED.all? { ENV[_1].present? }
  end

  # The settings still to add, for the console.
  def missing = REQUIRED.reject { ENV[_1].present? } + (webhook_secret ? [] : [ "SMS_WEBHOOK_SECRET" ])

  def webhook_secret = ENV["SMS_WEBHOOK_SECRET"].presence&.then { _1 if _1.length >= SECRET_MIN_LENGTH }

  def production? = ENV["APP_ENVIRONMENT"] == "production"

  # Everywhere but production, only these numbers get texts, so test data can't reach a client.
  def allowlist = ENV["SMS_ALLOWLIST"].to_s.split(/[,\n]/).filter_map { TextNumber.normalize(_1) }
  def allowed?(number) = production? || allowlist.include?(number)
end
