require "test_helper"

# NTF-09: quotes and invoices texted from the business's own phone.
class Admin::PhoneTextsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @business = businesses(:one)
    @business.update!(email: "office@example.com")
    within_business do
      @client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "(512) 555-0100" } ])
      lines = [ { "key" => "a", "name" => "Cleanup", "quantity" => "1", "unit_price" => "200", "taxable" => "0" } ]
      @quote = Quote.start(client: @client)
      @invoice = Invoice.start(client: @client)
      [ @quote, @invoice ].each do |document|
        document.title = "Spring cleanup"
        document.sync_line_items(lines)
        document.save!
      end
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  test "text comes first for a client with only a phone, and email for one with an email" do
    get new_admin_quote_send_path(@quote)
    assert_response :success
    assert_select "#text-it input[name='phone_text[to]'][value='(512) 555-0100']"
    assert_select "#text-it textarea", text: /Hi Maria, it's .+ from #{Regexp.escape(@business.name)}\. Here's your quote for Spring cleanup:/
    assert_select "input[name='quote_send[to]']", count: 0

    get new_admin_quote_send_path(@quote, by: "email")
    assert_select "input[name='quote_send[to]']"

    within_business { @client.contact_methods.create!(kind: "email", value: "maria@example.com") }
    get new_admin_quote_send_path(@quote)
    assert_select "input[name='quote_send[to]']"
    get new_admin_quote_send_path(@quote, by: "text")
    assert_select "#text-it"
  end

  test "texting a quote marks it sent and opens the phone's messages app with the client's link" do
    assert_no_enqueued_emails do
      post admin_quote_send_path(@quote), params: { channel: "text", phone_text: { to: "512-555-0100", message: "Hi Maria & co, your quote:" } }
    end
    assert_redirected_to new_admin_quote_send_path(@quote, by: "text")
    within_business do
      assert_equal "sent", @quote.reload.status
      assert_equal [ "text", "(512) 555-0100" ], @quote.sends.sole.then { [ _1.channel, _1.recipient ] }
      assert_equal "Opened as a text to (512) 555-0100", @quote.sends.sole.channel_label
    end

    follow_redirect!
    url = within_business { client_link_url(@quote.reload.active_client_link.token) }
    href = css_select("#ready-text a[data-open-text-target=link]").sole["href"]
    assert_equal "sms:+15125550100?&body=#{ERB::Util.url_encode("Hi Maria & co, your quote: #{url}")}", href
    assert_select "#text-qr svg"
    assert_select ".toast", count: 0 # what the page is handed isn't a message
    assert_select "#text-it", count: 0

    get new_admin_quote_send_path(@quote) # a reload starts over; it doesn't open by itself again
    assert_select "#ready-text", count: 0
    assert_select "#text-it button", text: /Text it again/
  end

  test "texting an invoice marks it sent" do
    post admin_invoice_send_path(@invoice), params: { channel: "text", phone_text: { to: "512-555-0100", message: "Your invoice:" } }
    follow_redirect!
    assert_select "#ready-text a[href^='sms:+15125550100']"
    within_business { assert_equal [ "sent", "text" ], [ @invoice.reload.status, @invoice.sends.sole.channel ] }
  end

  test "a number that can't be texted, or no message, sends nothing and keeps what was typed" do
    post admin_quote_send_path(@quote), params: { channel: "text", phone_text: { to: "12", message: "Hello there" } }
    assert_response :unprocessable_content
    assert_select "#text-it", text: /isn't a phone number we can text/
    assert_select "#text-it textarea", text: "Hello there"
    post admin_quote_send_path(@quote), params: { channel: "text", phone_text: { to: "512-555-0100", message: "x" * (PhoneTextForm::MAX_MESSAGE + 1) } }
    assert_response :unprocessable_content
    within_business { assert @quote.reload.draft? }
  end

  test "an email that fails comes back on the email form, even for a client with only a phone" do
    post admin_quote_send_path(@quote), params: { quote_send: { to: "nope", subject: "Quote" } }
    assert_response :unprocessable_content
    assert_select "input[name='quote_send[to]'][value=nope]"
  end

  test "a client marked Don't text isn't offered one, and a text to them is refused" do
    patch admin_client_path(@client), params: { client: { no_texts: "1" } }
    get admin_client_path(@client)
    assert_select "#no-texts", text: "Don't text"
    assert_select "a[href^='sms:']", count: 0

    get new_admin_quote_send_path(@quote)
    assert_select "#text-it", count: 0
    assert_select "input[name='quote_send[to]']"
    post admin_quote_send_path(@quote), params: { channel: "text", phone_text: { to: "512-555-0100", message: "Hi" } }
    assert_redirected_to new_admin_quote_send_path(@quote)
    within_business { assert @quote.reload.draft? }
  end

  test "the client page texts a phone" do
    get admin_client_path(@client)
    assert_select "a[href='sms:+15125550100']", text: "Text"
  end

  test "someone whose email isn't confirmed can't text a client" do
    users(:one).update_columns(confirmed_at: nil)
    post admin_quote_send_path(@quote), params: { channel: "text", phone_text: { to: "512-555-0100", message: "Hi" } }
    within_business { assert @quote.reload.draft? }
  end

  test "another business's quote can't be texted" do
    other = Tenancy.with_business(businesses(:two)) { Quote.start(client: Client.create!(display_name: "Ana", contact_methods_attributes: [ { kind: "phone", value: "5125550111" } ])).tap(&:save!) }
    post admin_quote_send_path(other), params: { channel: "text", phone_text: { to: "512-555-0111", message: "Hi" } }
    assert_response :not_found
  end

  test "a message too big for the code to scan is refused before anything is sent" do
    [ "🌿" * 250, "&" * 401, "草" * 400 ].each do |message|
      post admin_quote_send_path(@quote), params: { channel: "text", phone_text: { to: "512-555-0100", message: } }
      assert_response :unprocessable_content
    end
    within_business { assert @quote.reload.draft? }
    post admin_quote_send_path(@quote), params: { channel: "text", phone_text: { to: "512-555-0100", message: "é & " * 50 } }
    follow_redirect!
    assert_select "#text-qr svg"
  end

  test "the quote's page says it was opened as a text, and that clears a failed email's warning" do
    within_business do
      email = EmailMessage.create!(business: @business, to: "maria@example.com", kind: "quote_sent", subject: "Quote", status: "bounced", related: @quote)
      @quote.mark_sent!(by: users(:one), channel: "email", recipient: "maria@example.com", email_message: email)
      assert @quote.reload.undelivered_email
    end
    text_it
    within_business { assert_nil Quote.find(@quote.id).undelivered_email }
    get admin_quote_path(@quote)
    assert_select "#quote-activity li", /Opened as a text to \(512\) 555-0100 by/
    assert_select "#quote-link-after-undelivered", /you opened it as a text/
  end

  test "from the setup checklist, there's a way back to it" do
    get new_admin_quote_send_path(@quote, from: "setup")
    assert_select "#text-it input[name=from][value=setup]"
    text_it(from: "setup")
    follow_redirect!
    assert_select "#ready-text a[href=?]", admin_root_path, text: "Back to setup"
  end

  test "a $0.00 quote waits for its confirmation by text too" do
    within_business do
      @quote.sync_line_items([ { "key" => "a", "name" => "Cleanup", "quantity" => "1", "unit_price" => "0", "taxable" => "0" } ])
      @quote.save!
    end
    text_it
    within_business { assert @quote.reload.draft? }
    text_it(zero_total: ZeroTotalGuard::CONFIRMED)
    within_business { assert_equal "sent", @quote.reload.status }
  end

  private

  def text_it(to: "512-555-0100", **params)
    post admin_quote_send_path(@quote), params: { channel: "text", phone_text: { to:, message: "Your quote:" }, **params }
  end

  def within_business(&) = Tenancy.with_business(@business, &)
end
