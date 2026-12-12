require "test_helper"

# #673 (D3): until a business is 14 days old or on a paid plan, 20 client emails a day; one over
# is held and goes the next day; at most 3 CCs per send for everyone.
class Admin::NewAccountLimitsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @business = businesses(:one)
    @business.update_columns(created_at: 2.days.ago, billing_status: "trialing", timezone: "America/New_York")
    as_business(@business) do
      @client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def draft
    as_business(@business) do
      Quote.start(client: @client).tap do |quote|
        quote.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180" } ])
        quote.save!
      end
    end
  end

  def emails_sent_today(count, kind: "visit_reminder")
    as_business(@business) { count.times { EmailMessage.create!(kind:, to: "c#{_1}@example.com", status: "sent") } }
  end

  def send_quote(quote, cc: nil)
    post admin_quote_send_path(quote), params: { channel: "email", quote_send: { to: "maria@example.com", cc:, subject: "Your quote", message: "Hi" } }
  end

  test "the 21st client email of a new account's day is held with a plain message, not dropped" do
    emails_sent_today(19)
    assert_enqueued_emails(1) { send_quote(draft) }
    assert_match "is on its way", flash[:notice]

    quote = draft
    assert_no_enqueued_emails { send_quote(quote) }
    assert_equal "New accounts can email clients 20 times a day, and today's are used. Quote #{quote.number} goes to maria@example.com tomorrow. " \
                 "The limit ends 14 days after you joined, or when you choose a paid plan.", flash[:notice]
    held = as_business(@business) { EmailMessage.find_by!(related: quote) }
    assert_equal [ "held", "daily_limit", "Goes out tomorrow" ], [ held.status, held.hold_reason, held.status_label ]
    assert quote.reload.sent?, "the quote is sent; its email waits"

    assert_enqueued_emails(1) { post admin_test_email_path } # the owner's test email doesn't count and isn't held
  end

  test "no daily limit once the business is 14 days old or on a paid plan" do
    emails_sent_today(25)
    @business.update_columns(billing_status: "active")
    assert_enqueued_emails(1) { send_quote(draft) }
    @business.update_columns(billing_status: "trialing", created_at: 15.days.ago)
    assert_enqueued_emails(1) { send_quote(draft) }
  end

  test "held emails go the next day, oldest first, within that day's limit; all once the limit ends" do
    emails_sent_today(20)
    held = 22.times.map { |i| ClientMailer.send_later(:test_message, business: @business, to: "c#{i}@example.com", kind: "visit_reminder") }
    assert held.all?(&:daily_limit?)

    ReleaseHeldEmailsJob.perform_now # still today
    assert_equal 22, as_business(@business) { EmailMessage.held_for_limit.count }

    travel_to @business.time_zone.now.tomorrow.change(hour: 0, min: 7) do
      assert_enqueued_emails(20) { ReleaseHeldEmailsJob.perform_now }
      released = as_business(@business) { EmailMessage.where(id: held.map(&:id)).order(:id).to_a }
      assert_equal [ "queued" ] * 20 + [ "held" ] * 2, released.map(&:status)
      assert released.first.released_at
    end

    @business.update_columns(billing_status: "comped")
    assert_enqueued_emails(2) { ReleaseHeldEmailsJob.perform_now }
  end

  test "a business waiting for Shadetree's check keeps its emails until an operator releases them, within the day's limit" do
    emails_sent_today(18)
    @business.update_columns(send_review_requested_at: Time.current)
    held = 4.times.map { ClientMailer.send_later(:test_message, business: @business, to: "c#{_1}@example.com", kind: "visit_reminder") }
    assert_equal [ nil ] * 4, held.map(&:hold_reason), "held for the check"
    assert_no_enqueued_emails { ReleaseHeldEmailsJob.perform_now }

    sign_in_operator
    assert_enqueued_emails(2) { patch ops_send_review_path(@business.uid), params: { decision: "release" } }
    assert_match "2 emails over a new account's daily limit go tomorrow", flash[:notice]
    assert_equal [ "queued", "queued", "held", "held" ], as_business(@business) { EmailMessage.where(id: held.map(&:id)).order(:id).pluck(:status) }
  end

  test "at most 3 CCs on a quote, an invoice or a change order, for every business; the same address twice counts once" do
    @business.update_columns(billing_status: "active")
    quote = draft
    assert_no_enqueued_emails { send_quote(quote, cc: "a@example.com, b@example.com, c@example.com, d@example.com") }
    assert_response :unprocessable_content
    assert_select ".error-text", text: /can have up to 3 addresses/
    assert_enqueued_emails(1) { send_quote(quote, cc: "a@example.com, A@example.com, b@example.com, c@example.com") }

    form = QuoteSendForm.new(to: "maria@example.com", subject: "Invoice", cc: "a@x.com b@x.com;c@x.com,d@x.com") # invoices' and change orders' too
    assert_not as_business(@business) { form.valid? }
    assert_equal [ "can have up to 3 addresses" ], form.errors[:cc]
  end

  test "another business's held emails aren't released or counted with this one's" do
    other = businesses(:two)
    other.update_columns(created_at: 1.day.ago, billing_status: "trialing")
    as_business(other) { 20.times { EmailMessage.create!(kind: "visit_reminder", to: "x#{_1}@example.com", status: "sent") } }
    assert NewAccountLimits.reached?(other)
    assert_equal 20, NewAccountLimits.remaining_today(@business)
  end
end
