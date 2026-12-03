require "test_helper"

# #580: a renamed business's client email waits for an operator; clients can report an email or
# page; template links away from Shadetree are flagged; operators release or suspend.
class Ops::TrustTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @cache, Rails.cache = Rails.cache, ActiveSupport::Cache::MemoryStore.new # the form guard's used tokens
    @business = businesses(:one)
    @business.update!(name: "Oakline Lawn", email: "office@oakline.example")
    @owner = users(:one)
    as_business(@business) do
      @client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      @quote = Quote.start(client: @client)
      @quote.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180" } ])
      @quote.save!
    end
  end

  teardown { Rails.cache = @cache }

  def sign_in_owner
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def send_quote(quote)
    post admin_quote_send_path(quote), params: { channel: "email", quote_send: { to: "maria@example.com", subject: "Your quote", message: "Hi" } }
  end

  def new_draft
    as_business(@business) do
      Quote.start(client: @client).tap do |quote|
        quote.sync_line_items([ { "key" => "a", "name" => "Mulch", "quantity" => "1", "unit_price" => "40" } ])
        quote.save!
      end
    end
  end

  test "renaming before anything was sent holds nothing" do
    @business.update!(name: "Oakline Lawn & Garden")
    assert_not @business.send_review_pending?
  end

  test "after a rename, the next send is held for a check; the owner is told; an operator releases it and it goes" do
    sign_in_owner
    send_quote(@quote)
    assert_match "is on its way", flash[:notice]

    patch admin_business_path, params: { business: { name: "Oakline Billing Dept" } }
    assert_match "wait for a quick check by Shadetree", flash[:notice]
    assert @business.reload.send_review_pending?
    assert_equal "Oakline Lawn", @business.send_review_previous_name

    draft = new_draft
    assert_no_enqueued_emails { send_quote(draft) }
    assert_equal "Held for a quick check by Shadetree (usually within a few hours). Quote #{draft.number} goes to maria@example.com once it's checked.", flash[:notice]
    held = as_business(@business) { EmailMessage.find_by!(related: draft) }
    assert_equal [ "held", "Held for a quick check" ], [ held.status, held.status_label ]
    assert as_business(@business) { draft.reload.sent? }

    another = new_draft
    post admin_quote_send_path(another), params: { channel: "link" }
    assert_equal Business::SEND_REVIEW_LINK_ALERT, flash[:alert]
    assert as_business(@business) { another.reload.draft? }, "no link is handed out meanwhile"
    sign_out @owner

    sign_in_operator(users(:two))
    get ops_send_reviews_path
    assert_select "#held-#{@business.uid}", /Oakline Billing Dept.*was Oakline Lawn.*1 email held.*Quote sent to maria@example\.com/m
    assert_enqueued_emails 1 do
      patch ops_send_review_path(@business.uid), params: { decision: "release" }
    end
    assert_match "Released 1 email", flash[:notice]
    assert_not @business.reload.send_review_pending?
    assert_equal "queued", as_business(@business) { held.reload.status }
    assert AuditEntry.exists?(action: "business.sends_released", business: @business)
  end

  test "suspending instead: the held email never goes and the client links stop working" do
    as_business(@business) { @quote.mark_sent!(by: @owner, channel: "link") }
    link = as_business(@business) { @quote.client_link! }
    @business.update!(name: "Oakline Billing")
    assert @business.reload.send_review_pending?
    held = QuoteMailer.send_later(:sent, business: @business, to: "maria@example.com", kind: "quote_sent", related: @quote, quote_id: @quote.id, link_id: link.id)
    assert_equal "held", held.status

    sign_in_operator(users(:two))
    patch ops_send_review_path(@business.uid), params: { decision: "suspend", reason: " " }
    assert_match "Give a reason", flash[:alert]
    patch ops_send_review_path(@business.uid), params: { decision: "suspend", reason: "Posing as a bank" }
    assert @business.reload.suspended?
    assert_equal "failed", as_business(@business) { held.reload.status }
    get client_link_path(link.token)
    assert_response :gone
  end

  test "every client email and page ends with a report link; a report reaches the console" do
    as_business(@business) { @quote.mark_sent!(by: @owner, channel: "link") }
    link = as_business(@business) { @quote.client_link! }
    message = as_business(@business) { EmailMessage.create!(kind: "quote_sent", to: "maria@example.com", related: @quote) }
    email = with_fake_pdf_renderer { QuoteMailer.with(business_id: @business.id, email_message_id: message.id, quote_id: @quote.id, link_id: link.id).sent.message }
    html = Nokogiri::HTML(email.html_part.body.to_s)
    assert_match "Sent using Shadetree.", html.text
    report_link = html.at_css("a:contains('Report this email')")["href"]
    assert_includes email.text_part.body.to_s, "Report this email: #{report_link}"

    get client_link_path(link.token)
    assert_select "#report-page a", "Report this page"

    get URI(report_link).path
    assert_response :success
    assert_select "h1", "Report this email"
    assert_match "It came from Oakline Lawn through Shadetree", response.body

    post URI(report_link).path, params: { abuse_report: { note: " " }, **form_guard_params("report") }
    assert_response :unprocessable_content
    assert_select ".field", /Tell us what looks wrong/
    post URI(report_link).path, params: { abuse_report: { note: "Says it's from my bank", reporter_email: "Maria@Example.com" }, **form_guard_params("report", at: 20.seconds.ago) }
    assert_redirected_to report_sent_path
    report = AbuseReport.sole
    assert_equal [ @business, "email", "Quote", @quote.id, message.id, "maria@example.com" ],
                 [ report.business, report.source, report.document_type, report.document_id, report.email_message_id, report.reporter_email ]

    get report_path("forged")
    assert_response :not_found

    sign_in_operator(users(:two))
    get ops_send_reviews_path
    assert_select "#report-#{report.uid}", /Oakline Lawn.*an email about #{@quote.number}.*Says it's from my bank.*reply to maria@example\.com/m
    assert_select "#nav-trust", /Trust 1/
    patch handle_report_ops_send_reviews_path, params: { report: report.uid }
    assert report.reload.handled?
    get ops_send_reviews_path
    assert_select "#report-#{report.uid}", false
  end

  test "templates that link away from Shadetree are flagged, not refused" do
    as_business(@business) do
      MessageTemplate.create!(name: "Pay now", subject: "Pay your quote", body: "Pay here: https://pay.example.net/x and see {{business_name}}")
      MessageTemplate.create!(name: "Fine", subject: "Thanks", body: "No links here")
    end
    template = as_business(@business) { MessageTemplate.find_by!(name: "Pay now") }
    assert_equal [ "https://pay.example.net/x" ], template.offsite_links, "worked out when saved, not on every console load"
    sign_in_operator(users(:two))
    get ops_send_reviews_path
    assert_select "#template-links li", 1
    assert_select "#template-links", /Oakline Lawn.*Pay now.*https:\/\/pay\.example\.net\/x/m
    patch review_template_ops_send_reviews_path, params: { template: template.uid }
    assert AuditEntry.exists?(action: "message_template.links_reviewed", business: @business)
    get ops_send_reviews_path
    assert_select "#template-links li", 0, "reviewed links stay hidden"

    as_business(@business) { template.reload.update!(body: "Pay here: https://pay.example.net/other") }
    get ops_send_reviews_path
    assert_select "#template-links li", 1, "flagged again once the links change"
  end

  test "report links expire, and the report page names the business as the client saw it" do
    as_business(@business) { @quote.mark_sent!(by: @owner, channel: "link") }
    token = AbuseReport.token(business: @business, source: "page", document: @quote)
    @business.update!(name: "Renamed Co")
    get report_path(token)
    assert_match "It came from Oakline Lawn through Shadetree", response.body
    assert_no_match "Renamed Co", response.body
    travel AbuseReport::LINK_LIFETIME + 1.day do
      get report_path(token)
      assert_response :not_found
    end
  end

  test "a non-operator can't see the trust page" do
    sign_in @owner
    get ops_send_reviews_path
    assert_response :not_found
  end
end
