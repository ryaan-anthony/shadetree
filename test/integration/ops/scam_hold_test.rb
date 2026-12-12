require "test_helper"

# #673 (D3): scam wording in a business's first 14 days, or two clients' reports, hold its client
# email in #580's queue until an operator releases it or suspends the business.
class Ops::ScamHoldTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @business = businesses(:one)
    @business.update_columns(created_at: 3.days.ago, billing_status: "active") # no daily limit in the way
    as_business(@business) do
      @client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def draft(terms: nil)
    as_business(@business) do
      Quote.start(client: @client).tap do |quote|
        quote.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180" } ])
        quote.terms = terms if terms
        quote.save!
      end
    end
  end

  def send_quote(quote, subject: "Your quote")
    post admin_quote_send_path(quote), params: { channel: "email", quote_send: { to: "maria@example.com", subject:, message: "Hi" } }
  end

  def report(document, source: "page")
    AbuseReport.create!(business: @business, source:, note: "Looks wrong", document_type: document.class.name, document_id: document.id)
  end

  test "gift-card payment instructions hold the next email; the owner isn't told why; an operator sees it and releases it" do
    patch admin_business_path(tab: "documents"), params: { tab: "documents", business: { payment_instructions: "Pay with Google Play gift cards" } }
    assert_equal "Settings saved. Your next emails to clients wait for a quick check by Shadetree (usually within a few hours).", flash[:notice]
    @business.reload
    assert_equal [ "wording", "gift cards in payment instructions or terms" ], [ @business.send_review_reason, @business.send_review_detail ]

    quote = draft
    assert_no_enqueued_emails { send_quote(quote) }
    assert_match "Held for a quick check by Shadetree", flash[:notice]
    get admin_root_path
    assert_select "#send-review-banner", text: /quick check on your account/
    assert_select "#send-review-banner", text: /gift|wording|report/i, count: 0
    post admin_quote_send_path(quote), params: { channel: "link" }
    assert_match(/\AShadetree is doing a quick check before your next send/, flash[:alert])

    sign_in_operator
    get ops_send_reviews_path
    assert_select "#held-#{@business.uid}", text: /gift cards in payment instructions or terms.*Scam wording/m
    assert_enqueued_emails(1) { patch ops_send_review_path(@business.uid), params: { decision: "release" } }
    assert_not @business.reload.send_review_pending?
    assert_equal "wording", AuditEntry.where(action: "business.sends_released").last.data["held_for"]
  end

  test "an email's subject, a quote's terms or an email template with scam wording holds sends; suspend stops them" do
    assert_no_enqueued_emails { send_quote(draft, subject: "Your Microsoft account will be suspended") }
    assert_equal "\"suspended\" in an email", @business.reload.send_review_detail
    @business.clear_send_review!

    draft(terms: "Install AnyDesk so our technician can connect")
    assert_equal "a remote-access tool in quote #{Quote.unscoped.last.number}", @business.reload.send_review_detail
    @business.clear_send_review!

    as_business(@business) { MessageTemplate.create!(kind: "invoice_sent", subject: "Invoice", body: "Please verify your account first") }
    assert_equal "\"verify your account\" in an email template", @business.reload.send_review_detail

    sign_in_operator
    patch ops_send_review_path(@business.uid), params: { decision: "suspend", reason: "Tech-support scam" }
    assert @business.reload.suspended?
  end

  test "after 14 days scam wording doesn't hold anything" do
    @business.update_columns(created_at: 15.days.ago)
    assert_enqueued_emails(1) { send_quote(draft, subject: "Pay with gift cards") }
    assert_not @business.reload.send_review_pending?
  end

  test "two reports about different emails or pages hold sends, at any age; two about one quote don't" do
    @business.update_columns(created_at: 1.year.ago)
    first, second = draft, draft
    report(first)
    report(first, source: "email")
    assert_not @business.reload.send_review_pending?, "one quote's page and email count once"

    report(second)
    @business.reload
    assert_equal [ "reports", "2 reports from clients" ], [ @business.send_review_reason, @business.send_review_detail ]
    assert_no_enqueued_emails { send_quote(draft) }
  end

  test "another business's reports and wording don't hold this one" do
    other = businesses(:two)
    other.update_columns(created_at: 1.day.ago)
    other.update!(payment_instructions: "Gift cards only")
    2.times { |i| AbuseReport.create!(business: other, source: "email", note: "Scam #{i}") }
    assert other.reload.send_review_pending?
    assert_not @business.reload.send_review_pending?
    assert_enqueued_emails(1) { send_quote(draft) }
  end
end
