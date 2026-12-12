require "test_helper"

# QTE-08: a built-in Technician (quotes their requests, doesn't send their own) sends a draft of
# only services marked "Technicians can send without review", at their prices; anything else
# goes to Ready for review with the reason.
class Admin::SendWithoutReviewTest < ActionDispatch::IntegrationTest
  # A change committed after the send's page checks, before its transaction: the first plan check
  # (require_quote_allowance) runs after them. Inert unless a test sets the hook.
  module LateChange
    mattr_accessor :hook
    def can_serve?(...) = super.tap { LateChange.hook&.call.tap { LateChange.hook = nil } }
  end
  Entitlements.prepend(LateChange) unless Entitlements <= LateChange

  setup do
    travel_to Time.utc(2026, 11, 23, 15)
    @business = businesses(:one)
    @business.update!(timezone: "America/New_York", email: "office@example.com", plan_overrides: { "limits" => { "team_members" => nil } })
    @owner = users(:one)
    @tech = User.create!(email: "marcus@example.com", password: "password123", first_name: "Marcus", last_name: "Reyes", confirmed_at: Time.current)
    BusinessUser.create!(user: @tech, business: @business, role: "technician")
    as_business(@business) do
      @gutters = CatalogItem.create!(name: "Gutter clean", unit: "visit", unit_price: "150", send_without_review: true)
      @design = CatalogItem.create!(name: "Garden design", unit: "hour", unit_price: "90")
      @maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      @request_record = ServiceRequest.create!(client: @maria, source: "phone", description: "Gutters",
                                               services: [ { "catalog_item_id" => @gutters.id, "name" => "Gutter clean" } ])
      RequestFollowUp.assign!(@request_record, { user: @tech, scheduled_on: Date.new(2026, 11, 23) }, by: @owner).done!(by: @tech)
    end
    sign_in_as @tech
    post quote_admin_my_request_path(@request_record)
    @quote = as_business(@business) { Quote.order(:id).last }
  end

  teardown { LateChange.hook = nil }

  def sign_in_as(user, business: @business)
    sign_in user
    post switch_admin_business_path, params: { business: business.uid }
  end

  def autosave(**line)
    key, version = as_business(@business) { [ @quote.line_items.reload.first&.key || "k1", @quote.reload.lock_version ] }
    row = { key:, catalog_item: @gutters.uid, name: "Gutter clean", unit: "visit", unit_price: "150", quantity: "1", taxable: "1" }.merge(line)
    patch admin_quote_path(@quote), params: { quote: { lock_version: version, lines_present: "1", lines: { "0" => row } } }, as: :turbo_stream
  end

  def email_it(to: "maria@example.com", **params)
    post admin_quote_send_path(@quote), params: { quote_send: { to:, subject: "Your quote", message: "Hi" }, **params }
  end

  def status = as_business(@business) { @quote.reload.status }

  test "a qualifying draft: Send quote beside Ready for review; it goes to the client's email, counts, and the history says why" do
    get edit_admin_quote_path(@quote)
    assert_select "#review-state a#send-without-review[href=?]", new_admin_quote_send_path(@quote), /Send quote/
    assert_select "#review-state button[form=ready-for-review-form]", /Ready for review/
    get new_admin_quote_send_path(@quote)
    assert_response :success

    email_it(to: "someone@else.example")
    assert_select "[role=alert]", /email on file/
    assert_equal "draft", status
    assert_difference -> { as_business(@business) { UsageEvent.count } }, 1 do
      email_it(quote_send: { to: "maria@example.com", subject: "Gutters, Thursday", message: "Edited wording" })
    end
    assert_redirected_to admin_root_path
    as_business(@business) do
      @quote.reload
      assert_equal [ "sent", @tech ], [ @quote.status, @quote.sent_by ]
      event = @quote.events.sole
      assert_equal [ "sent_without_review", @tech ], [ event.kind, event.user ]
      assert_equal({ "services" => [ "Gutter clean" ], "total" => "$150.00", "cap" => nil }, event.data)
    end

    sign_in_as @owner
    get admin_quote_path(@quote)
    assert_select "main", /Sent without review by Marcus Reyes/
    assert_select "main", /Only services technicians can send without review, at their prices: Gutter clean. Total \$150.00./
  end

  test "by copy link: marked sent, and they land on the link to copy; sending it again is refused" do
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_redirected_to new_admin_quote_send_path(@quote)
    follow_redirect!
    assert_response :success
    link = as_business(@business) { ClientLink.active.find_by!(linkable: @quote) }
    assert_select "#sent-link input[value=?]", client_link_url(link.token)
    assert_select "form[action=?]", admin_quote_send_path(@quote), 0, "nothing more to send from here"
    assert_equal "sent", status
    assert_equal [ "sent_without_review" ], as_business(@business) { @quote.events.map(&:kind) }

    assert_no_difference -> { as_business(@business) { @quote.sends.count } } do
      post admin_quote_send_path(@quote), params: { channel: "link" } # a double submit
    end
    assert_redirected_to new_admin_quote_send_path(@quote)
    assert_equal "Quote #{@quote.number} was already sent.", flash[:notice]
    email_it
    assert_equal "Quote #{@quote.number} was already sent.", flash[:notice]
  end

  test "a draft that doesn't qualify: only Ready for review, the reason, and the send is refused" do
    autosave(unit_price: "140")
    assert_select "turbo-stream[target=review-state] template", html: /Ready for review/
    assert_no_match(/send-without-review/, response.body)
    assert_select "turbo-stream[target=without-review] template", html: /Gutter clean: price changed/
    get edit_admin_quote_path(@quote)
    assert_select "#send-without-review", 0
    assert_select "#review-reason", /Your role can't send quotes to clients without the office's review\. This one needs it: Gutter clean: price changed/

    # #590 (R3-50): opened directly, the send page says why instead of bouncing to the editor.
    get new_admin_quote_send_path(@quote)
    assert_response :forbidden
    assert_select "#role-cant-send", /Your role can't send quotes to clients without the office's review\..*Gutter clean: price changed/m
    assert_select "a[href=?]", edit_admin_quote_path(@quote), "Back to the quote"
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_equal "Your role can't send quotes to clients without the office's review. This one needs it (Gutter clean: price changed). Mark it ready for review instead.", flash[:alert]
    assert_equal "draft", status

    autosave(unit_price: "150")
    assert_select "turbo-stream[target=review-state] template", html: /send-without-review/
    post ready_admin_quote_path(@quote), params: { lock_version: as_business(@business) { @quote.reload.lock_version } }
    assert as_business(@business) { @quote.reload.ready_for_review? }, "they can still hand it over"
  end

  test "rechecked inside the send: a change saved after the page's checks stops it, by email or link" do
    late_edit = -> { LateChange.hook = -> { as_business(@business) { @quote.line_items.first.update_columns(unit_price_cents: 9_900) } } }
    late_edit.call
    email_it
    assert_redirected_to edit_admin_quote_path(@quote)
    assert_match "Gutter clean: price changed", flash[:alert]
    as_business(@business) { @quote.line_items.first.update_columns(unit_price_cents: 15_000) }
    late_edit.call
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_match "Gutter clean: price changed", flash[:alert]
    assert_equal "draft", status
    assert_equal 0, as_business(@business) { UsageEvent.count }
  end

  test "marked ready for review, it's the office's: no Send; a save that fails hides Send until one succeeds" do
    post ready_admin_quote_path(@quote), params: { lock_version: as_business(@business) { @quote.reload.lock_version } }
    get edit_admin_quote_path(@quote)
    assert_select "#send-without-review", 0
    assert_select "#ready-for-review", /the office sends it/
    autosave # changing it takes it back
    assert_select "turbo-stream[target=review-state] template", html: /send-without-review/

    patch admin_quote_path(@quote), params: { quote: { lock_version: as_business(@business) { @quote.reload.lock_version }, title: "x" * 200 } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_no_match(/send-without-review/, response.body)
    assert_select "turbo-stream[target=without-review] template", html: /once your changes save/
  end

  test "the cap, tax included, and a $0.00 quote after the usual confirmation" do
    @business.update!(without_review_cap: "100")
    get edit_admin_quote_path(@quote)
    assert_select "#review-reason", /Over \$100.00/
    @business.update!(without_review_cap: "150")
    autosave(quantity: "0")
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_redirected_to new_admin_quote_send_path(@quote)
    assert_equal "draft", status
    post admin_quote_send_path(@quote), params: { channel: "link", zero_total: "confirmed" }
    assert_equal "sent", status
  end

  test "no grace send: at the limit it's blocked, they're told to ask the owner, and can mark it ready" do
    @business.update!(plan_overrides: { "limits" => { "clients_served" => 1, "team_members" => nil } })
    get edit_admin_quote_path(@quote)
    assert_select "#send-without-review", 1, "one left still sends"
    as_business(@business) do
      other = Quote.start(client: Client.create!(display_name: "Ana Diaz", contact_methods_attributes: [ { kind: "phone", value: "5550100177" } ]))
      other.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "10" } ]) && other.save!
      other.mark_sent!(by: @owner, channel: "link")
    end
    get edit_admin_quote_path(@quote)
    assert_select "#send-without-review", 0
    assert_select "#client-limit-notice", /Ask John about a bigger plan/
    assert_select "#review-state button", /Ready for review/
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_redirected_to edit_admin_quote_path(@quote)
    assert_match "Ask John about a bigger plan, or mark it ready for review.", flash[:alert]
    assert_equal "draft", status
  end

  # #495, #493: a qualifying draft the send page would refuse doesn't offer Send or say "send it".
  test "a qualifying draft that needs a property or has a nameless line: no Send until it's fixed" do
    get edit_admin_quote_path(@quote)
    assert_select "#send-without-review", 1

    home = as_business(@business) do
      @maria.properties.create!(address_line1: "77 Lake Rd")
      @maria.properties.create!(address_line1: "9 Oak Ave").tap { @quote.update!(property: nil) }
    end
    get edit_admin_quote_path(@quote)
    assert_select "#send-without-review", 0
    assert_select "#review-reason", /You can still mark it ready for review/
    assert_select "#review-state button", /Ready for review/

    as_business(@business) { @quote.reload.update!(property: home) }
    autosave(name: "")
    get edit_admin_quote_path(@quote)
    assert_select "#send-without-review", 0
    assert_select "#review-reason", /You can still mark it ready for review/

    autosave(name: "Gutter clean")
    get edit_admin_quote_path(@quote)
    assert_select "#send-without-review", 1
  end

  test "without a confirmed email: the office's notice, and Ready for review" do
    @tech.update_columns(confirmed_at: nil)
    get edit_admin_quote_path(@quote)
    assert_select "#send-without-review", 0
    assert_select "#confirm-to-send", /Confirm your email address before sending anything to clients/
    assert_select "#review-state button", /Ready for review/
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_equal "draft", status
  end

  test "#519: with no phone or email on the business: the notice asks the owner, and Ready for review" do
    @business.update!(phone: nil, email: nil)
    get edit_admin_quote_path(@quote)
    assert_select "#send-without-review", 0
    assert_select "#needs-contact", /Ask John to add them in Settings/
    assert_select "#review-state button", /Ready for review/
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_equal "draft", status
  end

  test "roles: only members who quote requests and don't send their own; never a revision; the office is unaffected" do
    crew = as_business(@business) { Role.create!(name: "Crew", permissions: %w[field_work]) }
    @business.update!(plan_overrides: { "features" => { "custom_roles" => true }, "limits" => { "team_members" => nil } })
    @business.business_users.find_by!(user: @tech).update!(role: "custom", role_id: crew.id)
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_response :forbidden
    @business.business_users.find_by!(user: @tech).update!(role: "technician", role_id: nil)

    as_business(@business) { @quote.update_columns(revision: 2) }
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_response :not_found
    as_business(@business) { @quote.update_columns(revision: 1) }

    sign_in_as @owner
    autosave(unit_price: "99")
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_equal "sent", status, "the office sends anything"
    assert_empty as_business(@business) { @quote.events.to_a }, "and it isn't a send without review"
  end

  test "another business's service, even one marked to send without review, is only a custom line here" do
    theirs = as_business(businesses(:two)) { CatalogItem.create!(name: "Gutter clean", unit: "visit", unit_price: "150", send_without_review: true) }
    autosave(catalog_item: theirs.uid)
    assert_select "turbo-stream[target=without-review] template", html: /Gutter clean: not from your services/
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_equal "draft", status
  end

  test "another technician's draft in the same business is not found" do
    other = User.create!(email: "ann@example.com", password: "password123", first_name: "Ann", confirmed_at: Time.current)
    BusinessUser.create!(user: other, business: @business, role: "technician")
    sign_in_as other
    get new_admin_quote_send_path(@quote)
    assert_response :not_found
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_response :not_found
    assert_equal "draft", status
  end

  test "another business's technician never reaches it" do
    other = User.create!(email: "tech2@example.com", password: "password123", first_name: "Ann", confirmed_at: Time.current)
    BusinessUser.create!(user: other, business: businesses(:two), role: "technician")
    sign_in_as other, business: businesses(:two)
    assert_not_found_across_businesses { get new_admin_quote_send_path(@quote) }
    assert_not_found_across_businesses { post admin_quote_send_path(@quote), params: { channel: "link" } }
    assert_equal "draft", status
  end
end
