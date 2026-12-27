require "test_helper"

# QTE-04: sending a quote by email or as a copied link.
class Admin::QuoteSendsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one)
    @business.update!(email: "office@example.com")
    @quote = as_business(@business) do
      maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      quote = Quote.start(client: maria)
      quote.title = "Spring cleanup"
      quote.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180", "taxable" => "0" } ])
      quote.save!
      quote
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def fresh = as_business(@business) { @quote.reload }
  def usage_count = as_business(@business) { UsageEvent.where(subject: @quote).count }

  def send_email(**fields)
    post admin_quote_send_path(@quote), params: { quote_send: { to: "maria@example.com", subject: "Your quote", message: "Hi Maria" }.merge(fields) }
  end

  # PLT-30 (owner, 2026-12-19; 2026-12-21: the real email, beside the form when wide): the email as
  # the client gets it, following the form.
  test "the Send page shows the email: from, to and subject from the form, and the real email in a frame" do
    get new_admin_quote_send_path(@quote)
    assert_select ".form-split.form-split-send[data-controller~=email-preview]"
    assert_select "#quote_send_to[data-email-preview-target=toField]"
    assert_select "#quote_send_subject[data-email-preview-target=subjectField]"
    assert_select "#quote_send_message[data-email-preview-target=messageField][data-action*='input->email-preview#update']"
    assert_select "form #email-preview-narrow ~ input[type=submit]", 1, "inside the form, above Send"
    assert_select ".form-split-aside > #email-preview-wide", 1, "beside the form"
    %w[narrow wide].each do |place|
      assert_select "#email-preview-#{place}", /#{@business.name} via Shadetree/
      assert_select "#email-preview-#{place} iframe[sandbox][data-email-preview-target=frame][src=?]", email_preview_admin_quote_send_path(@quote)
    end
    assert_select "#email-preview-wide form#email-preview-poster[method=post][action=?] input[name='quote_send[message]']", email_preview_admin_quote_send_path(@quote)
    assert_select "form form", 0, "the poster isn't inside the Send form"

    get email_preview_admin_quote_send_path(@quote) # the usual wording, to start with
    assert_response :success
    assert_match "Spring cleanup", response.body
    assert_match ">View quote<", response.body
    assert_no_match(/href=/, response.body, "nothing in the preview goes anywhere")
    policy = response.headers["Content-Security-Policy"]
    assert_match(/style-src[^;]*'unsafe-inline'/, policy)
    assert_no_match(/style-src[^;]*nonce/, policy, "a nonce would switch 'unsafe-inline' off")
    assert_match(/script-src 'none'/, policy)
    assert_match(/frame-ancestors 'self'/, policy)

    # What's typed comes by POST, under names the logs filter.
    assert_no_difference -> { ActionMailer::Base.deliveries.size + as_business(@business) { EmailMessage.count } } do
      post email_preview_admin_quote_send_path(@quote), params: { quote_send: { subject: "Your quote", message: "Thanks for walking the yard with me." } }
    end
    assert_match "Thanks for walking the yard with me.", response.body
    get new_admin_quote_send_path(@quote)
    assert_match(/frame-src 'self'/, response.headers["Content-Security-Policy"])
  end

  test "the send page prefills the client's email, the subject and a message" do
    get new_admin_quote_send_path(@quote)
    assert_response :success
    assert_select "input[name='quote_send[to]'][value='maria@example.com']"
    assert_select "form[data-turbo-confirm]", 0, "office staff send without the crew's confirm (#590)"
    assert_select "input[name='quote_send[subject]'][value=?]", "Quote #{@quote.number} from #{@business.name}: Spring cleanup"
    assert_select "textarea[name='quote_send[message]']", /Hi Maria,/
    assert_select "form[action=?] button", admin_quote_send_path(@quote), /Get the link/
  end

  test "the quote's message to the client goes after the greeting (#651), else above the business's own wording (#488)" do
    as_business(@business) { @quote.update!(message: "Thanks for having us out.\r\nHere's what we discussed.") }
    get new_admin_quote_send_path(@quote)
    assert_select "textarea[name='quote_send[message]']", text: /\AHi Maria,\n\nThanks for having us out.\nHere's what we discussed.\n\nThanks for the chance/

    as_business(@business) do
      MessageTemplate.create!(kind: "quote_sent", subject: "Quote {{quote_number}}", body: "Hello {{client_first_name}}.")
      MessageTemplate.create!(name: "Spring offer", subject: "Offer", body: "Hey {{client_first_name}}.")
    end
    get new_admin_quote_send_path(@quote)
    note = "Thanks for having us out.\nHere's what we discussed."
    assert_select "textarea[name='quote_send[message]']", text: "#{note}\n\nHello Maria."
    assert_select("option", text: "Your usual wording") { assert_equal "#{note}\n\nHello Maria.", _1.first["data-message"] }
    assert_select("option", text: "Spring offer") { assert_equal "#{note}\n\nHey Maria.", _1.first["data-message"] }

    with_fake_pdf_renderer do
      send_email(message: "#{note}\n\nHello Maria.")
      perform_enqueued_jobs
      assert_match "Here's what we discussed.", ActionMailer::Base.deliveries.last.text_part.body.to_s
    end
    get new_admin_quote_send_path(@quote) # sending again starts from the note once, not twice
    assert_select "textarea[name='quote_send[message]']", text: "#{note}\n\nHello Maria."
  end

  test "the longest note above the longest template still fits the message and sends (#488)" do
    as_business(@business) do
      @quote.update!(message: "n" * 5_000)
      MessageTemplate.create!(kind: "quote_sent", subject: "Quote {{quote_number}}", body: "t" * 5_000)
    end
    get new_admin_quote_send_path(@quote)
    message = css_select("textarea[name='quote_send[message]']").first.text
    assert_equal 10_002, message.length
    with_fake_pdf_renderer { send_email(message:) }
    assert_redirected_to admin_quote_path(@quote)
    assert_equal "sent", fresh.status
  end

  test "without a message to the client, the email starts with the wording alone" do
    as_business(@business) { @quote.update!(message: "  ") }
    get new_admin_quote_send_path(@quote)
    assert_select "textarea[name='quote_send[message]']", text: /\AHi Maria,/
  end

  test "sending by email freezes the quote, records the send and usage once, and emails the client" do
    with_fake_pdf_renderer do
      send_email(cc: "partner@example.com")
      assert_redirected_to admin_quote_path(@quote)

      quote = fresh
      assert_equal "sent", quote.status
      assert_equal users(:one), quote.sent_by
      assert quote.sent_at
      assert_not quote.editable?
      send = as_business(@business) { quote.sends.first }
      assert_equal [ "email", "maria@example.com", "partner@example.com", users(:one) ], [ send.channel, send.recipient, send.cc, send.user ]
      assert_equal 1, usage_count

      perform_enqueued_jobs
      mail = ActionMailer::Base.deliveries.last
      assert_equal [ [ "maria@example.com" ], [ "partner@example.com" ], "Your quote" ], [ mail.to, mail.cc, mail.subject ]
      assert mail.attachments["Quote #{quote.number}.pdf"], "the quote PDF is attached"
      link = as_business(@business) { ClientLink.active.find_by!(linkable: quote) }
      assert_match "/c/#{link.token}", mail.html_part.body.to_s
      assert_match "Hi Maria", mail.text_part.body.to_s
      assert_equal "sent", as_business(@business) { send.reload.email_message.status }

      get edit_admin_quote_path(@quote)
      assert_redirected_to admin_quotes_path
    end
  end

  test "with a logo, the email nests the inline logo with the HTML and keeps the PDF a separate attachment" do
    @business.update!(logo: { io: file_fixture("logo.png").open, filename: "logo.png" })
    send_email
    perform_enqueued_jobs
    mail = ActionMailer::Base.deliveries.last
    assert_equal "multipart/mixed", mail.mime_type
    related = mail.parts.find { _1.mime_type == "multipart/related" }
    assert related, "the HTML and its inline logo sit together in multipart/related"
    logo = related.parts.find(&:inline?)
    assert_equal [ "image/png", "logo.png" ], [ logo.mime_type, logo.filename ]
    assert_includes mail.html_part.body.to_s, %(src="cid:#{logo.cid}")
    pdf = mail.attachments["Quote #{fresh.number}.pdf"]
    assert pdf, "the quote PDF is attached"
    assert_not pdf.inline?
    assert_equal "application/pdf", pdf.mime_type
  end

  test "sending again records another send, but no new usage" do
    with_fake_pdf_renderer do
      send_email
      sent_at = fresh.sent_at
      travel 1.hour do
        send_email(to: "maria.lopez@example.com")
      end
      assert_equal sent_at, fresh.sent_at
      assert_equal 2, as_business(@business) { @quote.sends.count }
      assert_equal 1, usage_count
      get admin_quote_path(@quote)
      assert_select "#sent-panel-h", /Sent/
      assert_select "li", /Emailed to maria.lopez@example.com/
    end
  end

  test "copy link marks the quote sent and counts once; the page then shows the link to copy" do
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_redirected_to new_admin_quote_send_path(@quote)
    assert_equal "sent", fresh.status
    assert_equal [ "link" ], as_business(@business) { @quote.sends.pluck(:channel) }
    assert_equal 1, usage_count
    follow_redirect!
    link = as_business(@business) { ClientLink.active.find_by!(linkable: @quote) }
    assert_select "input[value=?][data-clipboard-target=source]", client_link_url(link.token)
    assert_no_enqueued_emails
  end

  test "a bad, missing or refused address is a clear error and nothing is sent" do
    send_email(to: "not-an-email")
    assert_response :unprocessable_content
    assert_select ".field", /isn't a valid email address/
    send_email(to: "")
    assert_select ".field", /add the client's email address/
    send_email(cc: "a@example.com, nope")
    assert_select ".field", /isn't valid: nope/
    as_business(@business) { EmailSuppression.suppress!("maria@example.com", reason: "hard_bounce") }
    send_email
    assert_select ".field", /was refused by the mail server before/
    assert_equal "draft", fresh.status
    assert_equal 0, usage_count
    assert_no_enqueued_emails
  end

  test "an empty draft can't be sent" do
    as_business(@business) { @quote.line_items.delete_all }
    get new_admin_quote_send_path(@quote)
    assert_redirected_to edit_admin_quote_path(@quote)
    assert_equal "Add at least one line before sending.", flash[:alert]
  end

  test "a line with no name is kept while drafting but stops the send, with a note beside it (#493)" do
    as_business(@business) do
      @quote.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180" },
                               { "key" => "b", "name" => " ", "quantity" => "1", "unit_price" => "40" } ])
      @quote.save!
    end
    get new_admin_quote_send_path(@quote)
    assert_redirected_to edit_admin_quote_path(@quote)
    assert_equal "Line 2 has no name. Name it or remove it before sending.", flash[:alert]
    assert_no_difference -> { as_business(@business) { QuoteSend.count } } do
      send_email
    end
    assert fresh.draft?

    follow_redirect!
    assert_select ".toast[data-flash=line-names]", /Line 2 has no name/
    assert_select "#line-b .error-text", /Give this line a name before sending/
    assert_select "#line-a .error-text", false

    # Named, the next autosave clears the note; a line still nameless keeps it.
    lines = { "0" => { key: "a", name: "", quantity: "1", unit_price: "180" }, "1" => { key: "b", name: "Hedges", quantity: "1", unit_price: "40" } }
    patch admin_quote_path(@quote), params: { quote: { lock_version: fresh.lock_version, lines_present: "1", lines: } }, as: :turbo_stream
    assert_response :ok
    assert_select "turbo-stream[action=update][target=line-name-note-b]", 1
    assert_select "turbo-stream[target=line-name-note-a]", 0
    assert_select "turbo-stream[action=remove][targets='[data-flash=line-names]']", 0, "line 1 still has no name"

    # #590: once every line has a name, the refused send's toast goes too.
    lines["0"][:name] = "Leaf cleanup"
    patch admin_quote_path(@quote), params: { quote: { lock_version: fresh.lock_version, lines_present: "1", lines: } }, as: :turbo_stream
    assert_select "turbo-stream[action=remove][targets='[data-flash=line-names]']", 1
  end

  # #495 and #493 together: the property is asked for first, then the nameless line.
  test "a draft needing a property and with a nameless line: the property message, then the line's" do
    home = as_business(@business) do
      @quote.client.properties.create!(address_line1: "77 Lake Rd")
      @quote.client.properties.create!(address_line1: "9 Oak Ave").tap do
        @quote.update!(property: nil)
        @quote.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180" },
                                 { "key" => "b", "name" => "", "quantity" => "1", "unit_price" => "40" } ])
        @quote.save!
      end
    end
    get new_admin_quote_send_path(@quote)
    assert_redirected_to edit_admin_quote_path(@quote)
    assert_equal "Maria Lopez has more than one property. Choose the one this quote is for before sending.", flash[:alert]

    as_business(@business) { @quote.reload.update!(property: home) }
    get new_admin_quote_send_path(@quote)
    assert_redirected_to edit_admin_quote_path(@quote)
    assert_equal "Line 2 has no name. Name it or remove it before sending.", flash[:alert]
    assert fresh.draft?
  end

  test "an unconfirmed account can see the page but can't send" do
    unconfirmed = users(:unconfirmed)
    BusinessUser.create!(user: unconfirmed, business: @business, role: "admin", active: true)
    sign_in unconfirmed
    post switch_admin_business_path, params: { business: @business.uid }
    get new_admin_quote_send_path(@quote)
    assert_select ".banner-warning", /Confirm your email address/
    send_email
    assert_match "Confirm your email address", flash[:alert]
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_equal "draft", fresh.status
    assert_equal 0, usage_count
  end

  test "#519: with no phone or email on the business, the page says so and nothing can be sent" do
    @business.update!(phone: nil, email: nil)
    get new_admin_quote_send_path(@quote)
    assert_select "#needs-contact", /Add your business phone or email/ do
      assert_select "a[href=?]", edit_admin_business_path(back: new_admin_quote_send_path(@quote), anchor: "business_phone"), text: "Add them in Settings"
    end
    assert_select "input[type=submit][disabled][value=?]", "Send quote"
    assert_select "button[disabled]", /Get the link/
    assert_select "p", "Add your phone or email in Settings to get the link."
    send_email # from a page loaded before: back to the send page, which says why
    assert_redirected_to new_admin_quote_send_path(@quote)
    assert_nil flash[:alert]
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_equal "draft", fresh.status
    assert_equal 0, usage_count

    # Settings comes back to the send page once saved; a phone alone is enough.
    get edit_admin_business_path(back: new_admin_quote_send_path(@quote))
    assert_select "input[type=hidden][name=back][value=?]", new_admin_quote_send_path(@quote)
    # Sent with from=requests too (#540), back to the send page still wins.
    patch admin_business_path, params: { back: new_admin_quote_send_path(@quote), from: "requests", business: { phone: "555-0100" } }
    assert_redirected_to new_admin_quote_send_path(@quote)
    assert_equal "Settings saved.", flash[:notice]
    follow_redirect!
    assert_select "#needs-contact", false
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_equal "sent", fresh.status
  end

  test "#519: a sent quote can't be sent again once the business has no phone or email" do
    post admin_quote_send_path(@quote), params: { channel: "link" }
    @business.update!(phone: nil, email: nil)
    send_email
    assert_redirected_to new_admin_quote_send_path(@quote)
    assert_equal 1, as_business(@business) { @quote.sends.count }
  end

  test "#519: Settings only goes back to a send page" do
    [ "https://evil.example/admin/quotes/x/send/new", "//evil.example/admin", "/admin/clients", "/admin/quotes/x/send/new\n/evil" ].each do |back|
      patch admin_business_path, params: { back:, business: { phone: "555-0100" } }
      assert_redirected_to edit_admin_business_path, back
    end
  end

  test "technicians can't send the office's quotes (QTE-08: only their own drafts); other businesses' quotes aren't found" do
    sign_out :user
    assert_permission_matrix(owner: true, admin: true) { get new_admin_quote_send_path(@quote) }
    as_technician { get(new_admin_quote_send_path(@quote)) && assert_response(:not_found) }

    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
    theirs = as_business(businesses(:two)) do
      Quote.start(client: Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ]))
    end
    assert_not_found_across_businesses { get new_admin_quote_send_path(theirs) }
    assert_not_found_across_businesses { post admin_quote_send_path(theirs), params: { channel: "link" } }
  end

  test "a delivery problem shows on the quote and in the list" do
    with_fake_pdf_renderer do
      send_email
      as_business(@business) { @quote.sends.first.email_message.mark!("bounced", error: "The mail server refused this address (550 5.1.1).") }
      get admin_quote_path(@quote)
      assert_select "#quote-delivery-problem h2", "Email not delivered"
      assert_select "#quote-delivery-problem", /The email to maria@example.com on .* didn't arrive. The receiving mail server says this address doesn't exist/
      assert_select "#quote-delivery-problem", /Mail server code: 550 5.1.1/
      assert_select "#quote-delivery-problem a[href=?]", new_admin_quote_send_path(@quote), text: "Resend"
      assert_select ".page-head a", { text: /Send again/, count: 0 }, "Resend in the warning is the way to send again (owner, 2026-12-21)"
      get admin_quotes_path
      assert_select "#quote-#{@quote.uid}", /Email not delivered/
      assert_equal "sent", fresh.status # the client's link still works (owner decision)
      send_email # sent again and delivered: the warning goes, and Send again is back in the header
      get admin_quote_path(@quote)
      assert_select "#quote-delivery-problem", 0
      assert_select ".page-head a[href=?]", new_admin_quote_send_path(@quote), /Send again/
    end
  end

  test "a quote can be emailed at most five times a day" do
    with_fake_pdf_renderer do
      5.times { |i| send_email(to: "maria#{i}@example.com") }
      send_email
      assert_response :unprocessable_content
      assert_select "[role=alert]", /emailed 5 times today/
      assert_equal 5, as_business(@business) { @quote.sends.count }
      travel(25.hours) do
        send_email
        assert_redirected_to admin_quote_path(@quote)
      end
    end
  end

  test "a CC the mail server refused before is an error too" do
    as_business(@business) { EmailSuppression.suppress!("old@example.com", reason: "hard_bounce") }
    send_email(cc: "ok@example.com, old@example.com")
    assert_response :unprocessable_content
    assert_select ".field", /includes old@example.com, which the mail server refused before/
  end

  test "an expired quote can't be sent until its date is moved" do
    as_business(@business) { @quote.update_columns(expires_on: @business.today - 1) }
    get new_admin_quote_send_path(@quote)
    assert_redirected_to edit_admin_quote_path(@quote)
    assert_match "Change its valid-until date before sending", flash[:alert]
    post admin_quote_send_path(@quote), params: { channel: "link" }
    assert_equal "draft", fresh.status
    assert_equal 0, usage_count
  end

  test "a PDF that can't be made yet is retried, not failed" do
    with_fake_pdf_renderer(fail_with: PdfRenderer::Error.new("Chrome timed out")) do
      send_email
      perform_enqueued_jobs
      assert_enqueued_jobs 1, only: ClientMailDeliveryJob
      assert_equal "queued", as_business(@business) { @quote.sends.first.email_message.status }
    end
  end

  # #773: the mail server's backoff here once held an approval email for 20 minutes.
  test "while Chrome makes another PDF, the email tries again in seconds, every time" do
    freeze_time
    with_fake_pdf_renderer(fail_with: PdfRenderer::Busy.new("PDF renderer busy")) do
      send_email
      6.times do
        perform_enqueued_jobs(only: ClientMailDeliveryJob, at: 1.hour.from_now)
        retried = enqueued_jobs.select { _1["job_class"] == "ClientMailDeliveryJob" }.sole
        assert_in_delta OnePdfAtATime::BUSY_WAIT, Time.zone.parse(retried["scheduled_at"]) - Time.current, 2
      end
      assert_equal "queued", as_business(@business) { @quote.sends.first.email_message.status }
    end
  end

  test "a refused message with CCs blames no address" do
    with_fake_pdf_renderer do
      send_email(cc: "partner@example.com")
      FakeSmtpServer.run(rcpt: "550 5.1.1 no such user") do |settings|
        previous = [ QuoteMailer.delivery_method, QuoteMailer.smtp_settings ]
        QuoteMailer.delivery_method = :smtp
        QuoteMailer.smtp_settings = settings
        perform_enqueued_jobs
      ensure
        QuoteMailer.delivery_method, QuoteMailer.smtp_settings = previous
      end
      email = as_business(@business) { @quote.sends.first.email_message }
      assert_equal [ "bounced", "The mail server refused one of the addresses (550 5.1.1)." ], [ email.status, email.error ]
      assert_not as_business(@business) { EmailSuppression.suppressed?("maria@example.com") }
    end
  end

  test "the client's address and the note stay out of the request log" do
    logged = StringIO.new
    previous, Rails.logger = Rails.logger, ActiveSupport::Logger.new(logged)
    ActionController::Base.logger = Rails.logger
    with_fake_pdf_renderer { send_email(message: "Gate code 4321") }
    assert_match "[FILTERED]", logged.string
    assert_no_match "maria@example.com", logged.string
    assert_no_match "Gate code", logged.string
  ensure
    Rails.logger = ActionController::Base.logger = previous
  end

  test "a resend after a delivery problem clears the warning once it goes through" do
    with_fake_pdf_renderer do
      send_email
      as_business(@business) { @quote.sends.first.email_message.mark!("bounced", error: "refused") }
      send_email(to: "maria.lopez@example.com")
      perform_enqueued_jobs
      get admin_quote_path(@quote)
      assert_select "#quote-delivery-problem", 0
      get admin_quotes_path
      assert_no_match "Email not delivered", response.body
    end
  end

  test "an emailed link has at least a month left; a revoked one is replaced before sending" do
    with_fake_pdf_renderer do
      old = as_business(@business) { @quote.update_column(:status, "sent"); ClientLink.issue!(@quote, expires_at: 10.days.from_now) }
      send_email
      link = as_business(@business) { ClientLink.active.where(linkable: @quote).order(:created_at).last }
      assert_not_equal old, link
      assert_operator link.expires_at, :>, 30.days.from_now
      as_business(@business) { link.revoke! }
      perform_enqueued_jobs
      body = ActionMailer::Base.deliveries.last.text_part.body.to_s
      assert_no_match link.token, body
      assert_match %r{/c/\w{32}}, body
      assert_no_match "<time", body, "the plain-text part has no HTML"
    end
  end

  test "an unconfirmed account doesn't see a sent quote's link" do
    as_business(@business) { @quote.mark_sent!(by: users(:one), channel: "link") }
    link = as_business(@business) { @quote.client_link! }
    unconfirmed = users(:unconfirmed)
    BusinessUser.create!(user: unconfirmed, business: @business, role: "admin", active: true)
    sign_in unconfirmed
    post switch_admin_business_path, params: { business: @business.uid }
    get new_admin_quote_send_path(@quote)
    assert_no_match link.token, response.body
    assert_select "p", /Confirm your email address to see the link/
  end
end
