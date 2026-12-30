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
# Environments can't use each other's: the fingerprint names one router's certificate, so a URL
# copied from the other environment is refused before the password is sent, and each router's webhook
# carries its own environment's secret.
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
    return test_adapter if Rails.env.test?

    Rutos.from_env if configured?
  end

  def configured?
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
