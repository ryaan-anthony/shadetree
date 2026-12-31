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

  test "a text for a client who's gone waits for an operator, and never reaches another business's client" do
    texting_client(@two, agreed: false)
    texted!(@one)
    as_business(@one) { without_visits!(@client).destroy! }
    text = receive("Hello?")
    assert_equal [ "unclear", "no_client", nil, nil ], [ text.status, text.reason, text.business_id, text.client_id ]
    [ @one, @two ].each { |business| as_business(business) { assert_equal [ 0, 0 ], [ TextConversation.count, ClientEvent.count ] } }
    assert_not text.hand_over!(@one)
    text.update_columns(created_at: 31.days.ago)
    assert_includes IncomingText.prunable, text
    mismatched = IncomingText.new(sender: NUMBER, body: "x", body_digest: "x", received_at: Time.current, status: "received", business: @one, client: texting_client(@two, agreed: false))
    assert_not mismatched.valid?
  end

  test "a number one business blocked still reaches another that texted it" do
    texted!(@two, at: 20.days.ago)
    texted!(@one, at: 1.day.ago)
    as_business(@one) { TextBlock.create!(number: NUMBER) }
    assert_equal @two, receive("Yes please").business
  end

  test "two operators: the first to place a text places it" do
    texted!(@one)
    texted!(@two)
    text = receive("Hello?")
    stale = IncomingText.find(text.id)
    assert text.hand_over!(@one)
    assert_not stale.hand_over!(@two)
    assert_equal @one, text.reload.business
  end

  test "nothing's done with a text nobody has seen" do
    texted!(@one)
    seen = receive("Thanks").uid
    receive("One more thing")
    as_business(@one) do
      assert_not TextConversation.sole.done!(seen:)
      assert TextConversation.sole.unread?
      stale = TextConversation.sole
      TextConversation.sole.done!
      receive("And another")
      assert_not stale.done!(seen:)
      assert_not TextConversation.sole.done?
    end
  end

  test "the request a text started goes with it, unless someone worked on it, and pressing twice starts one" do
    @one.update!(text_idle_action: "request")
    texted!(@one)
    receive("Is my car ready?")
    assert_equal 1, requests.size
    as_business(@one) do
      assert_equal requests.sole, TextConversation.sole.start_request!(by: users(:one))
      TextConversation.sole.send_back!
      assert_empty requests
      assert_empty @client.events
    end
  end

  test "a request someone made from a text stays when the text goes" do
    texted!(@one)
    receive("Is my car ready?")
    as_business(@one) do
      TextConversation.sole.start_request!(by: users(:one))
      TextConversation.sole.send_back!
      assert_equal 1, requests.size
    end
  end

  test "a text found late in the gateway's inbox counts as one nobody has seen" do
    texted!(@one, at: 2.days.ago)
    seen = receive("Thanks").uid
    receive("Which day?", received_at: 1.day.ago)
    as_business(@one) { assert_not TextConversation.sole.done!(seen:) }
  end

  test "a conversation deleted as a text arrives is started again" do
    texted!(@one)
    receive("Hi")
    gone = conversation
    as_business(@one) { TextConversation.delete_all }
    first = true
    TextConversation.define_singleton_method(:find_by) { |*args, **given| first ? (first = false; gone) : super(*args, **given) }
    assert_equal "received", receive("Hello?").status
    TextConversation.singleton_class.remove_method(:find_by)
    assert conversation.unread?
  ensure
    TextConversation.singleton_class.remove_method(:find_by) if TextConversation.singleton_methods(false).include?(:find_by)
  end

  test "someone with an approved quote whose work isn't booked has open work" do
    as_business(@one) do
      assert_not @client.open_work?
      quote = Quote.start(client: @client)
      quote.sync_line_items([ { "key" => "k1", "name" => "Pruning", "quantity" => "1", "unit_price" => "60" } ])
      quote.save!
      quote.update_columns(status: "approved")
      assert @client.open_work?
      quote.update_columns(archived_at: Time.current)
      assert_not @client.open_work?
    end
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
      as_business(@one) { assert_equal 2, TextConversation.sole.last_run.count, "our automatic reply doesn't split what they wrote" }
      travel 1.minute
      send_all_texts
      assert_equal [ [ NUMBER, "We'll call you tomorrow." ] ], gateway.sent
      travel 25.hours
      receive("Sent hours ago, found now", received_at: 3.hours.ago)
      assert_equal 1, as_business(@one) { TextMessage.where(kind: "auto_reply").count }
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

  test "another client's text from a shared number isn't this one's yes" do
    with_text_gateway do
      other = as_business(@one) { Client.create!(display_name: "Sam Reyes", contact_methods_attributes: [ { kind: "phone", value: NUMBER } ]) }
      texted!(@one)
      receive("Hi")
      assert_equal [ nil, "no_consent" ], as_business(@one) { TextComposer.new(Client.find(other.id), by: users(:one)).then { [ _1.number, _1.problem ] } }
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
