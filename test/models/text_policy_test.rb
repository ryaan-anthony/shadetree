require "test_helper"

# NTF-07: who may be texted, when, and how many times a month.
class TextPolicyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  NUMBER = "2155550100"

  setup do
    @business = businesses(:one)
    allow_texts!(@business)
    @client = texting_client(@business)
  end

  def text(kind = "visit_reminder", client: @client, number: NUMBER, **)
    Tenancy.with_business(@business) { TextMessage.queue!(to: number, kind:, body: "Hello", client:, **) }
  end

  def reason(...) = with_text_gateway { text(...).reason }

  test "only a paid Business plan has texts, unless Shadetree switches them on or off for one business" do
    plan = plans(:pro)
    plan.update!(features: plan.features.merge("sms" => true))
    @business.update!(plan:, plan_overrides: {}, billing_status: "active")
    assert TextPolicy.available?(@business)
    %w[trialing free].each do |status|
      @business.update!(billing_status: status)
      assert_not TextPolicy.available?(@business), status
      assert_equal "not_on_plan", reason
    end
    @business.update!(plan_overrides: { "features" => { "sms" => true } })
    assert TextPolicy.available?(@business)
    @business.update!(billing_status: "active", plan_overrides: { "features" => { "sms" => false } })
    assert_not TextPolicy.available?(@business)
  end

  test "a downgrade while a text waits stops it" do
    with_text_gateway do |gateway|
      waiting = text
      @business.update!(plan_overrides: {})
      TextSender.send_next
      assert_equal [ "not_sent", "not_on_plan" ], outcome(waiting)
      assert_empty gateway.sent
    end
  end

  test "nobody is texted without their yes, at another number, or for no client" do
    assert_nil reason
    assert_equal "no_client", reason(client: nil)
    assert_equal "no_consent", reason(number: "2155550109")
    as_business(@business) { TextConsent.active.sole.end!("staff") }
    assert_equal "no_consent", reason
  end

  test "nobody is texted until the business schedules something with them, yes or not" do
    fresh = texting_client(@business, number: "2155550111", visited: false)
    ask = -> { reason("quote_ready", client: Client.unscoped.find(fresh.id), number: "2155550111", by: users(:one)) }
    assert_equal "not_scheduled", ask.call
    as_business(@business) do
      @request = ServiceRequest.create!(client: fresh, source: "phone", description: "Fence")
    end
    assert_equal "not_scheduled", ask.call, "asking for work isn't the business scheduling it"
    as_business(@business) { RequestFollowUp.assign!(@request, { user: users(:one), kind: "call", scheduled_on: @business.today + 1, timing: "anytime" }, by: users(:one)) }
    assert_nil ask.call
    as_business(@business) { @request.reload.follow_up.end!(by: users(:one), reason: "archived") }
    assert_nil ask.call, "it was scheduled, though it's over"
    visited = texting_client(@business, number: "2155550112")
    assert_nil reason("quote_ready", client: visited, number: "2155550112", by: users(:one))
  end

  test "another business scheduling with someone says nothing about this one" do
    texting_client(businesses(:two), number: "2155550111")
    fresh = texting_client(@business, number: "2155550111", visited: false)
    assert_equal "not_scheduled", reason(client: fresh, number: "2155550111")
  end

  test "someone who texted the business can be answered, and only answered" do
    as_business(@business) { TextConsent.delete_all }
    texted!(@business)
    IncomingText.receive(sender: NUMBER, body: "Are you coming?")
    assert_nil reason("reply", by: users(:one))
    assert_equal "no_consent", reason("visit_reminder")
    travel 91.days
    assert_equal "no_consent", reason("reply", by: users(:one))
  end

  test "each kind can be off, and receipts start off" do
    assert_equal "kind_off", reason("payment_receipt")
    @business.update!(text_choices: { "visit_reminder" => false, "payment_receipt" => true })
    assert_equal "kind_off", reason("visit_reminder")
    assert_nil reason("payment_receipt")
  end

  test "automatic texts wait for the business's hours; what a person sends doesn't" do
    @business.update!(text_any_time: false)
    with_text_gateway do |gateway|
      travel_to Time.utc(2026, 7, 2, 2, 30) # 10:30 pm in New York
      waiting = text
      assert_equal Time.utc(2026, 7, 2, 12), waiting.next_attempt_at
      sent = text("on_my_way", by: users(:one))
      assert_nil sent.next_attempt_at
      TextSender.send_next
      assert_equal 1, gateway.sent.size
      travel_to Time.utc(2026, 7, 2, 12, 1)
      TextSender.send_next
      assert_equal [ "sent", nil ], outcome(waiting)
    end
  end

  test "a text still waiting when the hours end goes when they start again" do
    @business.update!(text_any_time: false)
    with_text_gateway do |gateway|
      travel_to Time.utc(2026, 7, 2, 0, 59) # 8:59 pm
      waiting = text
      travel 2.minutes
      TextSender.send_next
      assert_empty gateway.sent
      travel_to Time.utc(2026, 7, 2, 12, 1)
      TextSender.send_next
      assert_equal [ "sent", nil ], outcome(waiting)
    end
  end

  test "follow-ups and payment reminders keep to 8 to 9 whatever the business's hours" do
    kind = TextKind.fetch("payment_reminder")
    assert_equal [ 480, 1260 ], TextHours.for(@business, kind)
    assert_nil TextHours.for(@business, TextKind.fetch("visit_reminder"))
    @business.assign_attributes(text_any_time: false, text_hours_from: 360, text_hours_until: 1080)
    assert_equal [ 480, 1080 ], TextHours.for(@business, kind)
    @business.assign_attributes(text_hours_from: 0, text_hours_until: 360)
    assert_equal [ 480, 1260 ], TextHours.for(@business, kind)
  end

  test "hours are the clock's, across time zones and daylight saving" do
    new_york, los_angeles = ActiveSupport::TimeZone["America/New_York"], ActiveSupport::TimeZone["America/Los_Angeles"]
    opens = ->(time, zone) { TextHours.wait_until(at: time, zone:, from: 480, till: 1260) }
    assert_nil opens.(Time.utc(2026, 7, 1, 12), new_york)
    assert_equal Time.utc(2026, 7, 1, 15), opens.(Time.utc(2026, 7, 1, 12), los_angeles)
    assert_equal Time.utc(2026, 3, 8, 12), opens.(Time.utc(2026, 3, 8, 3), new_york), "the clocks went forward that night"
    assert_equal Time.utc(2026, 11, 1, 13), opens.(Time.utc(2026, 11, 1, 2), new_york), "and back"
    assert_equal Time.utc(2026, 7, 2, 12), opens.(Time.utc(2026, 7, 2, 1), new_york), "9 pm is too late"
  end

  test "news of a visit that begins before the hours do goes now, and stays free of them" do
    @business.update!(text_any_time: false)
    with_text_gateway do |gateway|
      travel_to Time.utc(2026, 7, 2, 3) # 11 pm
      held = text("visit_changed", visit_at: Time.utc(2026, 7, 2, 14)) # 10 am
      assert_equal Time.utc(2026, 7, 2, 12), held.next_attempt_at
      early = text("visit_changed", visit_at: Time.utc(2026, 7, 2, 10)) # 6 am
      assert_nil early.next_attempt_at
      TextSender.send_next
      assert_equal [ "sent", nil ], outcome(early)
      assert_equal 1, gateway.sent.size
      travel_to Time.utc(2026, 7, 3, 0, 59) # 8:59 pm, and reached after 9
      late = text("visit_changed", visit_at: Time.utc(2026, 7, 3, 10))
      travel 2.minutes
      TextSender.send_next
      assert_equal [ "sent", nil ], outcome(late)
    end
  end

  test "the night the clocks go back can't hold a text forever" do
    @business.update!(text_any_time: false, text_hours_from: 90) # from 1:30 am
    second_pass = Time.utc(2026, 11, 1, 6, 10) # 1:10 am again: 1:30 was already once
    assert_nil TextHours.wait_until(at: second_pass, zone: @business.time_zone, from: 90, till: 1260)
    with_text_gateway do |gateway|
      travel_to Time.utc(2026, 11, 1, 5, 10) # 1:10 am
      waiting = text
      travel_to second_pass
      Timeout.timeout(5) { TextSender.send_next }
      assert_equal [ "sent", nil ], outcome(waiting)
      assert_equal 1, gateway.sent.size
    end
  end

  test "a text held again keeps only the life it had left" do
    @business.update!(text_any_time: false)
    with_text_gateway do
      travel_to Time.utc(2026, 7, 2, 0, 50) # 8:50 pm
      short = text(expires_in: 1.hour)
      travel 20.minutes
      TextSender.send_next
      assert_in_delta Time.utc(2026, 7, 2, 12, 40), as_business(@business) { short.reload.expires_at }, 1
    end
  end

  test "a yes doesn't outlive the number on the client" do
    as_business(@business) { ClientContactMethod.where(client: @client).update_all(normalized: "2155550123") } # as if both saved at once
    assert_equal "no_consent", reason
  end

  test "the month's allowance: counted in parts, never our own answers, and it stops everything but answers" do
    @business.update!(plan_overrides: @business.plan_overrides.deep_merge("limits" => { "texts" => 3 }))
    texted!(@business)
    as_business(@business) { TextMessage.last.update!(parts: 2) }
    texted!(@business, kind: "help")
    assert_equal [ 2, 1 ], TextAllowance.for(@business).then { [ _1.used, _1.remaining ] }
    texted!(@business)
    assert_equal "allowance_used", reason
    assert_equal "allowance_used", reason("reply", by: users(:one))
    IncomingText.receive(sender: NUMBER, body: "Are you coming?")
    assert_nil reason("reply", by: users(:one))
    travel 2.days
    assert_equal "allowance_used", reason("reply", by: users(:one)) if Date.current.month == 2.days.ago.month
    travel 40.days
    assert_nil reason
  end

  test "another business's texts don't count, even while the sender works across them" do
    2.times { texted!(businesses(:two)) }
    assert_equal 0, TextMessage.across { TextAllowance.for(@business).used }
  end

  test "1,000 a month unless the plan or Shadetree says otherwise, and none without the feature" do
    @business.update!(plan_overrides: { "features" => { "sms" => true } })
    assert_equal 1000, TextAllowance.for(@business).limit
    @business.plan.update!(limits: @business.plan.limits.merge("texts" => 500))
    assert_equal 500, @business.reload.entitlements.limit(:texts)
    @business.plan.update!(limits: @business.plan.limits.merge("texts" => nil))
    assert_nil @business.reload.entitlements.limit(:texts)
    @business.update!(plan_overrides: { "features" => { "sms" => false } })
    assert_equal 0, @business.reload.entitlements.limit(:texts)
  end

  test "owners hear once at 80% and once when it's gone" do
    travel_to Time.utc(2026, 7, 10, 16)
    @business.update!(plan_overrides: @business.plan_overrides.deep_merge("limits" => { "texts" => 5 }))
    told = -> { as_business(@business) { Notification.where(kind: "text_allowance").pluck(:title) } }
    with_text_gateway do
      3.times { texted!(@business) }
      text
      travel 1.minute
      TextSender.send_next
      assert_equal 1, told.call.size
      assert_match(/4 of your 5 texts/, told.call.first)
      text
      travel 1.minute
      TextSender.send_next
      assert_equal 2, told.call.size
      TextAllowance.notice!(@business)
      assert_equal 2, told.call.size
      @business.update!(plan_overrides: @business.plan_overrides.deep_merge("limits" => { "texts" => 100 }))
      TextAllowance.notice!(@business)
      @business.update!(plan_overrides: @business.plan_overrides.deep_merge("limits" => { "texts" => 5 }))
      TextAllowance.notice!(@business)
      assert_equal 3, told.call.size, "a raised allowance that runs out is told again"
      travel_to Time.utc(2026, 8, 10, 16)
      4.times { texted!(@business) }
      TextAllowance.notice!(@business)
      assert_equal 4, told.call.size
    end
  end
end
