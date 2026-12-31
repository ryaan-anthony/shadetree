require "test_helper"

# NTF-06: texts in the operator console.
class Ops::TextsTest < ActionDispatch::IntegrationTest
  setup { @one, @two = businesses(:one), businesses(:two) }

  def audits(action) = AuditEntry.where(action:)

  test "only operators, with a fresh code to change anything" do
    sign_in users(:one)
    get ops_texts_path
    assert_response :not_found
    sign_in_operator
    travel 6.minutes
    patch settings_ops_texts_path, params: { paused: "1" }
    assert_redirected_to new_ops_two_factor_verification_path(recent: 1)
    assert_not PlatformSetting.get("texts_paused")
  end

  test "the page and the console's home say how texting is going" do
    sign_in_operator
    get ops_texts_path
    assert_select "#text-status", /Not set up/
    assert_select "#texts-missing", /SMS_GATEWAY_URL/
    with_text_gateway do
      texted!(@one)
      queue_text(to: "2155550101")
      [ ops_texts_path, ops_root_path ].each do |path|
        get path
        assert_response :success
        assert_select "#text-status", /Working/
        assert_select "#texts-queued", "1"
        assert_select "#texts-today", "1 of 800"
      end
    end
  end

  test "the switch and the limits" do
    sign_in_operator
    patch settings_ops_texts_path, params: { texts_per_minute: "5", texts_per_day: "400" }
    assert_equal [ 5, 400 ], [ PlatformSetting.get("texts_per_minute"), PlatformSetting.get("texts_per_day") ]
    patch settings_ops_texts_path, params: { texts_per_minute: "0", texts_per_day: "400" }
    assert_equal 5, PlatformSetting.get("texts_per_minute")
    patch settings_ops_texts_path, params: { paused: "1" }
    assert PlatformSetting.get("texts_paused")
    patch settings_ops_texts_path, params: { paused: "0" }
    assert_not PlatformSetting.get("texts_paused")
    assert_equal 3, audits("texts.settings_changed").count
  end

  test "text messages start off in production and on elsewhere, and off leaves everything alone" do
    with_text_env("APP_ENVIRONMENT" => "staging") { assert TextGateway.on? }
    with_text_env("APP_ENVIRONMENT" => "production", "SMS_WEBHOOK_SECRET" => "s" * 40) do
      allow_texts!(@one)
      client = texting_client(@one)
      assert_not TextGateway.on?
      gateway = TextGateway.test_adapter = FakeTextGateway.new
      gateway.texts = [ TextGateway::Received.new(id: "1-1|4", key: "k4", sender: "+12155550100", body: "Hi", received_at: 1.hour.ago) ]
      sent = -> { as_business(@one) { TextMessage.queue!(to: "2155550100", kind: "reply", body: "Hello", client:, by: users(:one)) } }
      ask = lambda do
        CheckTextInboxJob.perform_now
        post inbound_texts_path, params: { sender: "+12155550100", message: "Hi", secret: "s" * 40 }
        [ response.status, IncomingText.count, sent.call.reason ]
      end
      assert_equal [ 404, 0, "switched_off" ], ask.call
      assert_not TextPolicy.offered?(@one.reload)
      sign_in_operator
      get ops_texts_path
      assert_select "#text-status", /Off/
      patch switch_ops_texts_path, params: { on: "1" }
      assert TextGateway.on?
      waiting = sent.call
      assert_equal "queued", waiting.status
      patch switch_ops_texts_path, params: { on: "0" }
      assert_equal [ 404, 0, "switched_off" ], ask.call
      send_all_texts
      assert_equal [ [], [], "switched_off" ], [ gateway.sent, gateway.removed, waiting.reload.reason ]
      patch switch_ops_texts_path, params: { on: "1" }
      status, stored, = ask.call
      assert_equal 204, status
      assert_operator stored, :>=, 1
      assert_equal 3, audits("texts.switched").count
      travel 6.minutes
      patch switch_ops_texts_path, params: { on: "0" }
      assert TextGateway.on?, "asks for a fresh code first"
    end
  ensure
    TextGateway.test_adapter = nil
  end

  test "one business is switched off and on from its page" do
    sign_in_operator
    patch ops_business_texts_path(@one), params: { paused: "1" }
    assert @one.reload.texts_paused_at
    get ops_business_path(@one)
    assert_select "#texts button", "Turn texts back on"
    patch ops_business_texts_path(@one), params: { paused: "0" }
    assert_nil @one.reload.texts_paused_at
  end

  test "an unclear reply is given to one of the businesses it could be for" do
    texted!(@one, at: 2.hours.ago)
    texted!(@two, at: 1.hour.ago)
    text = IncomingText.receive(sender: "2155550100", body: "Can we move it?")
    sign_in_operator
    get ops_texts_path
    assert_select "#nav-texts span", "1"
    assert_select "#incoming-text-#{text.uid} button", 2
    patch ops_text_path(text), params: { business: @two.uid }
    assert_equal [ "received", @two ], text.reload.then { [ _1.status, _1.business ] }
    entry = audits("texts.handed_over").sole
    assert_no_match(/5550100|move it/, entry.attributes.to_s)
    patch ops_text_path(text), params: { business: @one.uid }
    assert_response :not_found, "it has a business now"
  end

  test "a text a business sent back can't be given to it again" do
    texted!(@one)
    text = IncomingText.receive(sender: "2155550100", body: "Wrong number?")
    as_business(@one) { TextConversation.sole.send_back! }
    sign_in_operator
    get ops_texts_path
    assert_select "#incoming-text-#{text.uid}", /Sent back by #{@one.name}/
    assert_select "#incoming-text-#{text.uid} button", count: 0
    assert_select "#incoming-text-#{text.uid} input[name=business]"
  end

  test "junk stays in the quarantine, as plain text, until it's given to a business" do
    text = IncomingText.receive(sender: "3025550187", body: "<a href='https://x.test'>Win</a>")
    short = IncomingText.receive(sender: "7726", body: "Bill due")
    sign_in_operator
    get ops_texts_path(tab: "quarantined")
    assert_select "#incoming-texts a", 0
    assert_select "#incoming-text-#{short.uid} form", 0
    patch ops_text_path(text), params: { business: "nope" }
    assert_equal "quarantined", text.reload.status
    patch ops_text_path(text), params: { business: @one.uid }
    assert_match "no client with that number", flash[:alert]
    assert_equal [ "quarantined", 0 ], [ text.reload.status, audits("texts.handed_over").count ]
    texting_client(@one, number: "3025550187", agreed: false)
    patch ops_text_path(text), params: { business: @one.uid }
    assert_equal @one, text.reload.business
  end
end
