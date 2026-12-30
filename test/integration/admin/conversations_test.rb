require "test_helper"

# NTF-08: Messages, for the office and for technicians.
class Admin::ConversationsTest < ActionDispatch::IntegrationTest
  NUMBER = "2155550100"

  setup do
    @business = businesses(:one)
    allow_texts!(@business)
    @client = texting_client(@business)
  end

  def receive(body, number: NUMBER) = IncomingText.receive(sender: number, body:)
  def said(client = @client) = as_business(@business) { TextMessage.where(client_id: client.id, kind: "reply").order(:id).pluck(:body, :status, :reason) }
  def conversation = as_business(@business) { TextConversation.find_by(client_id: @client.id) }

  def technician!
    @business.business_users.find_or_create_by!(user: users(:two)).update!(role: "technician")
    sign_in users(:two)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def visit_on(date, client: @client, user: users(:two))
    as_business(@business) do
      job = Job.create!(client:, title: "Mow", created_by: users(:one))
      job.visits.create!(scheduled_on: date, timing: "anytime", duration_minutes: 60).tap { _1.assignments.create!(user:) }
    end
  end

  test "there's no Messages without texts, and what was said stays readable when the plan goes" do
    @business.update!(plan_overrides: {})
    sign_in users(:one)
    get admin_conversations_path
    assert_response :not_found
    sign_in users(:one) # a 404 in a test keeps no session
    get admin_root_path
    assert_select ".side-link", text: /Messages/, count: 0
    texted!(@business)
    receive("Hi")
    with_text_gateway { get admin_conversation_path(@client) }
    assert_response :success
    assert_select "#text-composer", /part of the Business plan/
    assert_select "#text-composer textarea", 0
  end

  test "the list is unread first, opening one reads it, and a link hovered over doesn't" do
    other = texting_client(@business, number: "2155550101")
    sign_in users(:one)
    get admin_conversations_path
    assert_select ".empty-state, .card", /No messages yet/
    with_text_gateway do
      texted!(@business)
      texted!(@business, number: "2155550101")
      receive("First, see https://x.test")
      travel 1.minute
      receive("Second", number: "2155550101")
      get admin_conversation_path(other), headers: { "X-Sec-Purpose" => "prefetch" }
      get admin_conversations_path
      assert_select ".side-count", /2/
      get admin_conversation_path(other)
      assert_select "#text-composer textarea[name=body]"
      get admin_conversations_path
      assert_equal [ "conversation-#{@client.uid}", "conversation-#{other.uid}" ], css_select("#conversation_results li").map { _1["id"] }
      assert_select "#conversation-#{@client.uid}", /Unread:.*First, see/m
      get admin_conversation_path(@client)
      assert_select "#text-thread .text-in", /https/
      assert_select "#text-thread .text-in a", 0
    end
  end

  test "search finds names and words, in this business only" do
    texted!(@business)
    receive("The gate code is 4417")
    texted!(businesses(:two), number: "2155550199")
    receive("gate", number: "2155550199")
    sign_in users(:one)
    get admin_conversations_path # a search leaves the session as it was
    { "gate CODE" => 1, "Texts 2155" => 1, "100%" => 0, "nothing" => 0 }.each do |q, found|
      post search_admin_conversations_path, params: { q: }
      assert_select "#conversation_results li", found, q
    end
  end

  test "the office writes, is told why a text can't go, and tries again" do
    with_text_gateway do |gateway|
      sign_in users(:one)
      get admin_conversation_path(@client)
      assert_select "#text-body", /#{@business.name}:/, "says who it is the first time"
      2.times { post texts_admin_conversation_path(@client), params: { body: " On our way " } }
      assert_equal [ [ "On our way", "queued", nil ] ], said, "pressed twice, sent once"
      gateway.results << [ :refused, "30" ]
      send_all_texts
      get admin_conversation_path(@client)
      assert_select ".text-failed", /On our way/
      assert_select "#text-thread form input[name=body][value='On our way']"
      post texts_admin_conversation_path(@client), params: { body: "On our way" }
      send_all_texts
      assert_equal %w[not_sent sent], said.map(&:second)
      [ "", "#{@business.name}: ", "x" * 1001 ].each { |body| post texts_admin_conversation_path(@client), params: { body: } }
      receive("STOP")
      post texts_admin_conversation_path(@client), params: { body: "Wait" }
      assert_equal 2, said.size
      get admin_conversation_path(@client)
      assert_select "#text-composer", /They replied STOP/
      assert_select "#text-thread", /Stopped texts/
    end
  end

  test "a client who hasn't agreed is asked first" do
    as_business(@business) { TextConsent.active.sole.end!("staff") }
    with_text_gateway do
      sign_in users(:one)
      get admin_conversation_path(@client)
      assert_select "#text-composer textarea", 0
      post admin_client_text_consent_path(@client), params: { number: NUMBER, how: "phone", from: "messages" }
      assert_redirected_to admin_conversation_path(@client)
      follow_redirect!
      assert_select "#text-composer textarea"
    end
  end

  test "the open page asks for what's new, and gets nothing when nothing is" do
    texted!(@business)
    receive("Hi")
    sign_in users(:one)
    get admin_conversation_path(@client)
    seen = css_select("#text-thread [data-version]").first["data-version"]
    get thread_admin_conversation_path(@client, seen:), as: :turbo_stream
    assert_response :no_content
    receive("Hello?")
    get thread_admin_conversation_path(@client, seen:), as: :turbo_stream
    assert_match "Hello?", response.body
    assert_not conversation.unread?
  end

  test "done, reopened, a request started, blocked and unblocked, moved and sent back" do
    other = as_business(@business) { Client.create!(display_name: "Sam Reyes", contact_methods_attributes: [ { kind: "phone", value: NUMBER } ]) }
    with_text_gateway do
      texted!(@business)
      text = receive("Do you do gutters?")
      sign_in users(:one)
      get admin_conversation_path(@client)
      assert_select "#no-open-work button", /Start a request/
      patch done_admin_conversation_path(@client), params: { seen: "older" }
      assert_not conversation.done?
      patch done_admin_conversation_path(@client), params: { seen: text.uid }
      get admin_conversations_path(tab: "done")
      assert_select "#conversation-#{@client.uid}"
      patch reopen_admin_conversation_path(@client)
      assert_not conversation.done?
      post start_request_admin_conversation_path(@client)
      request = as_business(@business) { ServiceRequest.sole }
      assert_redirected_to admin_service_request_path(request)
      assert_equal [ "Do you do gutters?", "Text", users(:one) ], [ request.description, request.source_label, request.created_by ]
      patch block_admin_conversation_path(@client)
      get admin_conversation_path(@client)
      assert_select "#text-composer", /You blocked this number/
      patch unblock_admin_conversation_path(@client)
      as_business(@business) { assert_not TextBlock.on?(@business, NUMBER) }
      patch move_admin_conversation_path(@client), params: { to: "nobody" }
      assert_equal @client.id, text.reload.client_id
      patch move_admin_conversation_path(@client), params: { to: other.uid, seen: text.uid }
      assert_equal other.id, text.reload.client_id
      patch send_back_admin_conversation_path(other), params: { seen: text.uid }
      assert_equal "unclear", text.reload.status
    end
  end

  test "a technician reads the texts of clients on their own visits, from the day before to the day after, and writes none" do
    texted!(@business)
    receive("Dog is inside")
    technician!
    visit = visit_on(@business.today + 2)
    get admin_conversation_path(@client)
    assert_response :not_found
    [ 1, 0, -1 ].each do |days|
      as_business(@business) { visit.update_columns(scheduled_on: @business.today + days) }
      get admin_conversation_path(@client)
      assert_response :success, days.to_s
    end
    assert_select "#text-composer", 0
    assert_select "#text-thread", /Dog is inside/
    assert conversation.unread?, "the office hasn't read it"
    get admin_conversations_path
    assert_select "#conversation_results li", 1
    post texts_admin_conversation_path(@client), params: { body: "Hi" }
    assert_response :forbidden
    assert_empty said
    as_business(@business) { visit.update_columns(status: "cancelled") }
    get admin_conversation_path(@client)
    assert_response :not_found
    visit_on(@business.today, user: users(:one))
    get admin_conversations_path
    assert_select "#conversation_results li", 0
  end

  test "someone who hasn't confirmed their email can't text clients" do
    users(:one).update_columns(confirmed_at: nil)
    with_text_gateway do
      sign_in users(:one)
      get admin_conversation_path(@client)
      assert_select "#text-composer textarea", 0
      post texts_admin_conversation_path(@client), params: { body: "Hi" }
      assert_empty said
    end
  end

  test "a technician doesn't see texts about quotes and invoices" do
    texted!(@business, kind: "invoice_ready")
    texted!(@business, kind: "visit_reminder")
    technician!
    visit_on(@business.today)
    get admin_conversation_path(@client)
    assert_select "#text-thread .text-bubble", 1
    as_business(@business) { TextMessage.find_by!(kind: "invoice_ready").update!(body: "Invoice $145") }
    receive("Thanks")
    post search_admin_conversations_path, params: { q: "$145" }
    assert_select "#conversation_results li", 0
    sign_in users(:one)
    get admin_conversation_path(@client)
    assert_select "#text-thread .text-out, #text-thread .text-auto", 2
    post search_admin_conversations_path, params: { q: "$145" }
    assert_select "#conversation_results li", 1
  end

  test "a block can be undone when the conversation has gone" do
    with_text_gateway do
      texted!(@business)
      text = receive("Hi")
      sign_in users(:one)
      patch block_admin_conversation_path(@client)
      patch send_back_admin_conversation_path(@client), params: { seen: text.uid }
      assert_nil conversation
      patch unblock_admin_conversation_path(@client)
      as_business(@business) { assert_not TextBlock.on?(@business, NUMBER) }
    end
  end

  test "another business's client is not found" do
    theirs = texting_client(businesses(:two), number: "2155550199")
    sign_in users(:one)
    get admin_conversation_path(theirs)
    assert_response :not_found
    sign_in users(:one)
    post texts_admin_conversation_path(theirs), params: { body: "Hi" }
    assert_response :not_found
    sign_in users(:one)
    post admin_conversations_path, params: { client: theirs.uid }
    assert_redirected_to new_admin_conversation_path
  end

  test "the client page has the same conversation, its timeline the same texts, and erasing takes them" do
    with_text_gateway do
      texted!(@business)
      receive("Dog is inside")
      sign_in users(:one)
      get admin_client_path(@client)
      assert_select "#client-conversation .text-in", /Dog is inside/
      assert_select "#client-timeline", /They texted: “Dog is inside”/
      post texts_admin_conversation_path(@client), params: { body: "Thanks", from: "client" }
      assert_redirected_to admin_client_path(@client, anchor: "client-conversation")
      as_business(@business) do
        sent, _name = DataExport.table("texts_sent").generate
        received, _name = DataExport.table("texts_received").generate
        assert_match "Thanks", sent
        assert_match "Dog is inside", received
        ClientErasure.new(@client, by: users(:one)).erase!
        assert_equal [ 0, 0, 0, 0 ], [ TextConversation.count, TextMessage.count, IncomingText.where(business_id: @business.id).count, Notification.where(kind: "text_received").count ]
      end
      get admin_conversation_path(@client)
      assert_response :not_found
    end
  end

  test "Settings has what happens when a client with no open work texts" do
    sign_in users(:one)
    save = ->(**given) { patch admin_text_settings_path, params: { business: { text_hours_from: 480, text_hours_until: 1260, text_any_time: "0", **given } } }
    save.call(text_idle_action: "reply", text_idle_reply: "")
    assert_response :unprocessable_content
    save.call(text_idle_action: "reply", text_idle_reply: "We'll call you.")
    assert_equal [ "reply", "We'll call you." ], @business.reload.then { [ _1.text_idle_action, _1.text_idle_reply ] }
    get admin_text_settings_path
    assert_select "#business_text_idle_action_reply[checked]"
  end
end
