require "test_helper"

# NTF-08: which conversation a client's text is in, what it starts, and what the team is told.
class TextConversationTest < ActiveSupport::TestCase
  NUMBER = "2155550100"

  setup do
    @one, @two = businesses(:one), businesses(:two)
    allow_texts!(@one)
    @client = texting_client(@one)
  end

  def receive(body, number: NUMBER, **) = IncomingText.receive(sender: number, body:, **)
  def conversation = as_business(@one) { TextConversation.find_by(client_id: @client.id) }
  def notices(kind = "text_received") = as_business(@one) { Notification.where(kind:).order(:id).to_a }
  def requests = as_business(@one) { ServiceRequest.where(client_id: @client.id).to_a }
  def write!(body = "On our way") = as_business(@one) { TextConversation.write!(@client, number: NUMBER, body:, by: users(:one)) }

  test "a reply is in the conversation with the client last texted, and automatic texts alone don't start one" do
    with_text_gateway do
      texted!(@one)
      assert_nil conversation
      text = receive("Dog's inside")
      assert_equal [ "received", @one, @client.id ], [ text.status, text.business, text.client_id ]
      assert conversation.unread?
      as_business(@one) { assert_equal [ "text_received" ], @client.events.pluck(:kind) }
    end
  end

  test "two clients share the number: it goes to the one last texted, and can be moved" do
    other = as_business(@one) { Client.create!(display_name: "Sam Reyes", contact_methods_attributes: [ { kind: "phone", value: NUMBER } ]) }
    texted!(@one, at: 1.hour.ago)
    as_business(@one) { TextMessage.create!(client: other, number: NUMBER, kind: "visit_reminder", body: "Tomorrow", status: "sent", attempted_at: 5.minutes.ago, sent_at: 5.minutes.ago) }
    text = receive("Which gate?")
    assert_equal other.id, text.client_id
    as_business(@one) do
      theirs = TextConversation.sole
      assert_equal [ @client ], theirs.others_with_number.to_a
      theirs.move_to!(@client)
      assert_equal @client.id, text.reload.client_id
      assert_equal [ @client.id ], TextConversation.pluck(:client_id), "the other had nothing more in it"
      assert_equal [ 0, 1 ], [ other.events.count, @client.events.count ]
    end
  end

  test "a text for a client who's gone, or erased, waits in the quarantine" do
    texted!(@one)
    as_business(@one) { @client.destroy! }
    assert_equal [ "quarantined", "no_client", nil ], receive("Hello?").then { [ _1.status, _1.reason, _1.business_id ] }
  end

  test "not for us: the texts since our last go to the console, and nothing stays behind" do
    texted!(@one, at: 2.days.ago)
    receive("Thanks!", received_at: 1.day.ago)
    texted!(@one, at: 1.hour.ago)
    texts = [ receive("Is my car ready?"), receive("It's Jo") ]
    as_business(@one) do
      TextConversation.sole.send_back!
      assert_equal [ "Thanks!" ], IncomingText.for_client(@client).pluck(:body)
      assert_not TextConversation.sole.unread?
      assert_equal 1, @client.events.where(kind: "text_received").count
    end
    texts.each { assert_equal [ "unclear", nil, nil, @one ], _1.reload.then { |t| [ t.status, t.business_id, t.client_id, t.returned_by ] } }
    client = texting_client(@two, agreed: false)
    assert texts.first.hand_over!(@two)
    assert_equal client.id, texts.first.reload.client_id
    as_business(@two) { assert TextConversation.sole.unread? }
  end

  test "one notice while it's unread, another after an hour or once it's been read" do
    texted!(@one)
    receive("Hi")
    receive("Are you there?")
    assert_equal [ "Texts 2155550100 texted" ], notices.map(&:title)
    travel 61.minutes
    receive("Hello?")
    assert_equal 2, notices.size
    conversation.then { |c| as_business(@one) { c.read! } }
    receive("One more")
    assert_equal 3, notices.size
    assert_equal "/admin/conversations/#{@client.uid}", notices.last.path
  end

  test "a technician is told on the day of the visit, and only then" do
    @one.business_users.find_or_create_by!(user: users(:two)).update!(role: "technician")
    visit = as_business(@one) do
      job = Job.create!(client: @client, title: "Mow", created_by: users(:one))
      job.visits.create!(scheduled_on: @one.today + 1, timing: "anytime", duration_minutes: 60).tap { _1.assignments.create!(user: users(:two)) }
    end
    texted!(@one)
    receive("See you tomorrow")
    assert_empty notices("visit_text_received")
    as_business(@one) { visit.update_columns(scheduled_on: @one.today) }
    travel 61.minutes
    receive("Running late")
    assert_equal [ users(:two) ], notices("visit_text_received").map(&:user)
    assert_equal [ users(:one) ], notices.map(&:user).uniq
  end

  test "no open work: nothing starts unless the business says so" do
    texted!(@one)
    receive("Do you do gutters?")
    assert_empty requests
    @one.update!(text_idle_action: "request")
    receive("And windows?")
    assert_equal [ [ "text", "And windows?", nil ] ], requests.map { [ _1.source, _1.description, _1.created_by ] }
    receive("Hello?")
    assert_equal 1, requests.size, "there's open work now"
  end

  test "the automatic reply goes at once, at any hour, once a day, and only with no open work" do
    with_text_gateway do |gateway|
      @one.update!(text_idle_action: "reply", text_idle_reply: "We'll call you tomorrow.", text_any_time: false)
      travel_to Time.utc(2027, 1, 5, 7) # 2 am
      texted!(@one, at: 1.day.ago)
      receive("Do you do gutters?")
      receive("Anyone?")
      travel 1.minute
      send_all_texts
      assert_equal [ [ NUMBER, "We'll call you tomorrow." ] ], gateway.sent
      travel 25.hours
      as_business(@one) { ServiceRequest.create!(client: @client, source: "phone", description: "Gutters") }
      receive("Any news?")
      send_all_texts
      assert_equal 1, gateway.sent.size
    end
  end

  test "a reply isn't lost when telling the team fails" do
    texted!(@one)
    broken = ->(*, **) { raise "no notices today" }
    NotificationType.singleton_class.alias_method(:real_deliver, :deliver)
    NotificationType.define_singleton_method(:deliver, &broken)
    assert_equal "received", receive("Hi").status
    assert conversation.unread?
  ensure
    NotificationType.singleton_class.alias_method(:deliver, :real_deliver)
  end

  test "a blocked number is neither heard nor texted, but its STOP counts" do
    with_text_gateway do
      texted!(@one)
      receive("Spam")
      as_business(@one) { TextConversation.sole.block!(by: users(:one)) }
      assert_equal [ "quarantined", "blocked" ], receive("More spam").then { [ _1.status, _1.reason ] }
      assert conversation.done?
      assert_equal [ "not_sent", "blocked" ], outcome(write!)
      assert_equal "command", receive("STOP").status
      assert TextOptOut.stopped?(NUMBER)
    end
  end

  test "done comes back on the next text" do
    texted!(@one)
    receive("Thanks")
    as_business(@one) { conversation.update!(done_at: Time.current) }
    receive("One more thing")
    assert_not conversation.done?
  end

  test "the thread has both sides, what each answers, and only the automatic texts that went" do
    with_text_gateway do
      texted!(@one, at: 2.hours.ago)
      receive("Great", received_at: 1.hour.ago)
      write!("See you then")
      send_all_texts
      as_business(@one) do
        TextMessage.create!(client: @client, number: NUMBER, kind: "invoice_ready", body: "Emailed instead", status: "not_sent", reason: "kind_off")
        thread = TextThread.new(@client)
        assert_equal [ "Hello", "Great", "See you then" ], thread.items.map { _1.text.body }
        assert_equal "Hello", thread.items.second.answers.body
        before = thread.version
        assert_equal before, TextThread.new(@client).version
        assert_equal %w[text_received text_sent], @client.events.order(:id).pluck(:kind)
        receive("STOP")
        assert_not_equal before, TextThread.new(@client).version
        assert TextThread.new(@client).stopped_at
      end
    end
  end

  test "who can be texted, and at which number" do
    with_text_gateway do
      composer = -> { as_business(@one) { TextComposer.new(Client.find(@client.id), by: users(:one)).then { [ _1.number, _1.problem ] } } }
      assert_equal [ NUMBER, nil ], composer.call
      as_business(@one) { TextConsent.active.find_by(client: @client).end!("staff") }
      assert_equal [ nil, "no_consent" ], composer.call
      texted!(@one)
      receive("Call me back")
      assert_equal [ NUMBER, nil ], composer.call, "writing in is a yes to an answer"
      receive("STOP")
      assert_equal [ NUMBER, "stopped" ], composer.call
      as_business(@one) { @client.contact_methods.destroy_all }
      assert_equal [ nil, "no_number" ], composer.call
    end
  end
end
