require "test_helper"

# NTF-06: queueing, pacing and sending through the shared line.
class TextMessageTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @one, @two = businesses(:one), businesses(:two)
    @cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end
  teardown { Rails.cache = @cache }

  test "a queued text goes out in the background and is only ever called sent" do
    with_text_gateway do |gateway|
      text = nil
      assert_enqueued_with(job: SendTextsJob) { text = queue_text(to: "+1 (215) 555-0100") }
      assert_equal [ "2155550100", "queued" ], [ text.number, text.status ]
      perform_enqueued_jobs
      assert_equal [ [ "2155550100", "See you tomorrow" ] ], gateway.sent
      assert_equal [ "sent", nil ], outcome(text)
      assert_not_includes TextMessage::STATUSES, "delivered"
    end
  end

  test "texts that can't go are recorded with why, and never reach the gateway" do
    with_text_gateway do |gateway|
      assert_equal [ "not_sent", "invalid_number" ], outcome(queue_text(to: "876-555-0100"))
      assert_equal "invalid_number", queue_text(to: "+44 20 7946 0000").reason
      TextOptOut.stop!("2155550100", keyword: "STOP")
      assert_equal "stopped", queue_text.reason
      @one.update!(texts_paused_at: Time.current)
      assert_equal "off_for_business", queue_text(to: "2155550101").reason
      assert_equal "queued", queue_text(@two, to: "2155550101").status
      @two.suspend!(reason: "spam")
      travel 1.minute
      third = queue_text(businesses(:one).tap { _1.update!(texts_paused_at: nil) }, to: "2155550103")
      send_all_texts
      assert_equal [ "2155550103" ], gateway.sent.map(&:first), "the suspended business's is passed over, not stuck on"
      assert_equal [ "sent", nil ], outcome(third)
    end
    assert_equal "not_set_up", queue_text(to: "2155550102").reason
  end

  test "outside production only the approved list gets texts, and an empty list is nobody" do
    with_text_gateway(env: { "APP_ENVIRONMENT" => "staging", "SMS_ALLOWLIST" => "+1 215-555-0100, 2155550109" }) do
      assert queue_text.queued?
      assert_equal "not_on_test_list", queue_text(to: "2155550101").reason
    end
    with_text_gateway(env: { "APP_ENVIRONMENT" => "staging", "SMS_ALLOWLIST" => nil }) { assert_equal "not_on_test_list", queue_text.reason }
    with_text_gateway(env: { "APP_ENVIRONMENT" => nil, "SMS_ALLOWLIST" => nil }) { assert_equal "not_on_test_list", queue_text.reason }
  end

  test "one line for everyone: paced across businesses, urgent ones first" do
    with_text_gateway do |gateway|
      queue_text(body: "first")
      queue_text(@two, body: "second", to: "2155550101")
      queue_text(@two, body: "on my way", to: "2155550102", priority: TextMessage::URGENT)
      freeze_time
      assert_in_delta 6, TextSender.send_next, 0.1
      assert_in_delta 6, TextSender.send_next, 0.1, "too soon for another"
      assert_equal [ "on my way" ], gateway.sent.map(&:last)
      travel 7.seconds
      TextSender.send_next
      travel 7.seconds
      assert_nil TextSender.send_next
      assert_equal [ "on my way", "first", "second" ], gateway.sent.map(&:last)
    end
  end

  test "the day's limit holds texts, but not our answer to a STOP; one that waits too long expires" do
    PlatformSetting.set!("texts_per_day", 1)
    with_text_gateway do |gateway|
      sent, late = queue_text, queue_text(body: "late", to: "2155550101", expires_in: 1.hour)
      send_all_texts(limit: 2)
      assert_equal [ "sent", nil ], outcome(sent)
      assert_equal [ "queued", nil ], outcome(late)
      IncomingText.receive(sender: "2155550100", body: "STOP")
      travel 1.minute
      TextSender.send_next
      assert_equal 2, gateway.sent.size
      travel 1.hour
      TextSender.send_next
      assert_equal [ "not_sent", "expired" ], outcome(late)
    end
  end

  test "a gateway that's down is tried again, then given up on; a refused number isn't" do
    with_text_gateway do |gateway|
      gateway.results = [ [ :retry, "open_timeout" ] ] * 9
      text = queue_text
      send_all_texts
      assert_equal [ "not_sent", "gateway_down" ], outcome(text)
      assert_equal TextSender::RETRY_AFTER.size + 1, gateway.sent.size

      gateway.results = [ [ :refused, "http_422" ] ]
      refused = queue_text(to: "2155550101")
      travel 1.minute
      send_all_texts
      assert_equal [ "not_sent", "refused" ], outcome(refused)
      assert_equal TextSender::RETRY_AFTER.size + 2, gateway.sent.size
    end
  end

  test "when nobody can tell whether it went, it isn't sent twice" do
    with_text_gateway do |gateway|
      gateway.results = [ [ :uncertain, "read_timeout" ] ]
      unsure = queue_text
      send_all_texts
      assert_equal [ "not_sent", "uncertain" ], outcome(unsure)

      lost = queue_text(to: "2155550101")
      TextMessage.across { lost.update!(status: "sending", attempted_at: Time.current) } # the app stopped here
      assert_nil TextSender.send_next
      assert_equal "sending", outcome(lost).first, "it may still be going"
      travel 6.minutes
      TextSender.send_next
      assert_equal [ "not_sent", "uncertain" ], outcome(lost)
      assert_equal 1, gateway.sent.size
    end
  end

  test "the switch for everyone holds texts until it's back on" do
    with_text_gateway do |gateway|
      text = queue_text
      PlatformSetting.set!("texts_paused", true)
      assert_nil TextSender.send_next
      assert_equal [ "queued", nil ], outcome(text)
      PlatformSetting.set!("texts_paused", false)
      TextSender.send_next
      assert_equal 1, gateway.sent.size
    end
  end

  def alerts
    found = []
    reporter = Class.new { define_method(:report) { |error, context:, **| found << [ error.message, context.slice(:failures, :code) ] } }.new
    Rails.error.subscribe(reporter)
    yield
    found
  ensure
    Rails.error.unsubscribe(reporter)
  end

  def result(outcome, code = nil) = TextGateway::Result.new(outcome:, code:)

  test "failures in a row raise one alert, without a number or text" do
    assert_equal([ [ TextGatewayHealth::FAILING, { failures: 3, code: "http_403" } ] ], alerts { 4.times { TextGatewayHealth.sent(result(:retry, "http_403")) } })
    assert TextGatewayHealth.failing?
    TextGatewayHealth.sent(result(:sent))
    assert_not TextGatewayHealth.failing?
    assert_equal [ TextGatewayHealth::REFUSING ], alerts { 3.times { TextGatewayHealth.sent(result(:refused, "http_422")) } }.map(&:first)
  end

  test "an inbox that can be read doesn't hide sending that fails" do
    found = alerts do
      3.times do
        TextGatewayHealth.sent(result(:retry, "http_403"))
        TextGatewayHealth.checked
      end
    end
    assert_equal [ TextGatewayHealth::FAILING ], found.map(&:first)
    assert_equal [ TextGatewayHealth::UNREACHABLE ], alerts { 3.times { TextGatewayHealth.checked("open_timeout") } }.map(&:first)
  end

  test "settings that can't be right hold a text, and say so" do
    with_text_gateway do
      text = queue_text
      original = TextGateway.method(:adapter)
      TextGateway.define_singleton_method(:adapter) { raise TextGateway::Error, "bad_fingerprint" }
      found = alerts { 3.times { assert_nil TextSender.send_next } }
      assert_equal [ TextGatewayHealth::FAILING ], found.map(&:first)
      assert_equal [ "queued", nil ], outcome(text)
    ensure
      TextGateway.define_singleton_method(:adapter, original)
    end
  end

  test "a business sees only its own texts, and inspecting one shows no number or words" do
    with_text_gateway do
      text = queue_text
      Tenancy.with_business(@two) { assert_not TextMessage.exists?(text.id) }
      assert_raises(Tenancy::NoBusinessError) { TextMessage.count }
      assert_no_match(/2155550100|tomorrow/, text.inspect)
    end
  end
end
