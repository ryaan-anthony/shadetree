require "test_helper"

# NTF-06: the gateway's webhook. The secret is the only way in, and nothing it carries is logged.
class Inbound::TextsTest < ActionDispatch::IntegrationTest
  include InboundEmailHelpers # capture_json_log

  SECRET = "s" * 40

  def deliver(secret: SECRET, sender: "+12155550100", message: "Running late", headers: {}, **options)
    post inbound_texts_path, params: { sender:, message:, secret: }, headers:, **options
  end

  test "a text with the secret is stored, as a form or as JSON" do
    with_text_env("SMS_WEBHOOK_SECRET" => SECRET) do
      texted!(businesses(:one))
      deliver
      assert_response :no_content
      assert_equal [ businesses(:one), "Running late" ], IncomingText.sole.then { [ _1.business, _1.body ] }
      deliver(message: "¿Mañana?", as: :json)
      assert_response :no_content
      assert_equal "¿Mañana?", IncomingText.order(:id).last.body
      post inbound_texts_path, params: "sender=+12155550100&message=Está bien&secret=#{SECRET}", headers: { "CONTENT_TYPE" => "application/x-www-form-urlencoded" }
      assert_response :no_content
      assert_equal "Está bien", IncomingText.order(:id).last.body, "a router that doesn't encode accents"
    end
  end

  test "a wrong or missing secret, or no sender, is refused, and guessing is slowed down" do
    cache, Rails.cache = Rails.cache, ActiveSupport::Cache::MemoryStore.new
    with_text_env("SMS_WEBHOOK_SECRET" => SECRET) do
      deliver(secret: "guess")
      assert_response :unauthorized
      post inbound_texts_path, params: "%ZZ", headers: { "CONTENT_TYPE" => "text/plain" }
      assert_response :unauthorized
      deliver(sender: "")
      assert_response :unprocessable_content
      deliver(message: "x" * 40_000)
      assert_response 413
      30.times { deliver(secret: "guess") }
      assert_response :too_many_requests
      assert_equal 0, IncomingText.count
    end
  ensure
    Rails.cache = cache
  end

  test "it doesn't exist through Cloudflare, or without a proper secret set" do
    with_text_env("SMS_WEBHOOK_SECRET" => SECRET) do
      deliver(headers: { "CF-Ray" => "abc" })
      assert_response :not_found
      deliver(headers: { "CF-Connecting-IP" => "203.0.113.9" })
      assert_response :not_found
    end
    with_text_env("SMS_WEBHOOK_SECRET" => "short") { deliver(secret: "short") }
    assert_response :not_found
    with_text_env("SMS_WEBHOOK_SECRET" => nil) { deliver(secret: "") }
    assert_response :not_found
  end

  test "no number, words or secret reach the log" do
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to(logger)
    with_text_env("SMS_WEBHOOK_SECRET" => SECRET) { deliver(message: "gate code is 4411") }
    assert_match(/inbound\/texts/, log.string)
    logged = log.string.lines.reject { _1.match?(/INSERT|SELECT|UPDATE/) }.join # SQL is only logged in development and tests
    assert_no_match(/5550100|gate code|#{SECRET}/, logged)
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end
end
