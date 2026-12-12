require "test_helper"

# #581 (owner, 2026-12-02: freeze at send): a sent quote or invoice keeps the business's and the
# client's details as sent. Editing the client and the business afterwards changes neither the
# client page, nor the emails about it, nor its PDF; the three agree. Drafts stay live.
class Client::SentDetailsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @business = businesses(:one)
    @business.update!(name: "Oakline Lawn", email: "office@oakline.example", confirmed_email: "office@oakline.example", phone: "555-380-0000", brand_color: "#0369a1",
                      address_line1: "1 Yard Way", city: "Austin", logo: Rack::Test::UploadedFile.new(file_fixture("logo.png"), "image/png"))
    @owner = users(:one)
    as_business(@business) do
      @client = Client.create!(display_name: "Maria Lopez", company_name: "Lopez Rentals",
                               contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ],
                               properties_attributes: [ { address_line1: "12 Elm St", city: "Austin", billing: true } ])
      @quote = Quote.start(client: @client)
      @quote.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180" } ])
      @quote.save!
      @quote.mark_sent!(by: @owner, channel: "link")
      @invoice = Invoice.start(client: @client)
      @invoice.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180" } ])
      @invoice.save!
      @invoice.mark_sent!(by: @owner, channel: "link")
      @quote_link = @quote.client_link!
      @invoice_link = @invoice.client_link!
    end
  end

  def edit_everything
    @business.update!(name: "Renamed Billing", phone: "555-999-1111", email: "new@renamed.example", brand_color: "#be123c", address_line1: "9 Other Rd",
                      logo: Rack::Test::UploadedFile.new(file_fixture("logo.png"), "image/png", original_filename: "other.png"))
    as_business(@business) do
      @client.update!(display_name: "Maria Gomez", company_name: "Gomez Homes", contact_methods_attributes: [ { id: @client.contact_methods.first.id, kind: "email", value: "maria.new@example.com" } ])
      @client.properties.first.update!(address_line1: "77 New St")
    end
  end

  def assert_as_sent(text, client: true)
    assert_includes text, "Oakline Lawn"
    assert_includes text, "Maria Lopez" if client
    assert_not_includes text, "Renamed Billing"
    assert_not_includes text, "Maria Gomez"
    assert_not_includes text, "77 New St"
    assert_not_includes text, "555-999-1111"
  end

  test "the client page, the email and the PDF keep the details the quote was sent with, and agree" do
    original_logo = @business.logo.blob
    edit_everything

    get client_link_path(@quote_link.token)
    assert_response :success
    assert_select ".quote-doc-meta", /Maria Lopez.*Lopez Rentals.*12 Elm St/m
    assert_select "a[href='tel:+15553800000']"
    assert_select "a[href='mailto:office@oakline.example']"
    assert_select "#business-address", /1 Yard Way/
    assert_select "title", /Oakline Lawn/
    assert_match "--color-brand: #0369a1", response.body
    assert_as_sent(response.body)

    pdf = as_business(@business) { Quote.find(@quote.id).pdf_html }
    assert_as_sent(pdf)
    assert_includes pdf, "12 Elm St"
    quote = as_business(@business) { Quote.find(@quote.id) }
    assert_equal original_logo, as_business(@business) { quote.details.branding.logo_attachment.blob }, "the logo it went out with is kept"
    assert ActiveStorage::Blob.exists?(original_logo.id), "replacing the business's logo doesn't delete the one a document was sent with"

    message = as_business(@business) { EmailMessage.create!(kind: "quote_approved", to: "maria@example.com", related: @quote) }
    as_business(@business) { @quote.reload.record_response!(:approve, by: @owner, signer_name: "Maria Lopez", message: "By phone") }
    with_fake_pdf_renderer do
      email = QuoteMailer.with(business_id: @business.id, email_message_id: message.id, quote_id: @quote.id).approved
      assert_as_sent(email.html_part.body.to_s, client: false)
      assert_as_sent(email.text_part.body.to_s, client: false)
      assert_includes email[:from].to_s, "Oakline Lawn via Shadetree"
      assert_equal [ "office@oakline.example" ], email.reply_to
    end
  end

  test "the invoice page, receipt and PDF agree on the details as sent; later emails go to the client's current address" do
    edit_everything

    get client_link_path(@invoice_link.token)
    assert_select ".quote-doc-meta", /Maria Lopez.*Lopez Rentals.*12 Elm St/m
    assert_as_sent(response.body)
    assert_as_sent(as_business(@business) { Invoice.find(@invoice.id).pdf_html })

    payment = as_business(@business) { @invoice.record_payment!(by: @owner, amount: "50", received_on: @business.today, payment_method: "cash") }
    assert_equal "maria.new@example.com", as_business(@business) { @client.reload.primary_email.value }, "the client's email isn't frozen"
    message = as_business(@business) { EmailMessage.create!(kind: "payment_receipt", to: "maria.new@example.com", related: payment) }
    email = PaymentMailer.with(business_id: @business.id, email_message_id: message.id, payment_id: payment.id).receipt
    assert_equal [ "maria.new@example.com" ], email.to
    assert_as_sent(email.html_part.body.to_s, client: false)
    assert_includes email.subject, "from Oakline Lawn"
  end

  test "a draft reads the live records, and sending a revision takes the details again" do
    edit_everything
    as_business(@business) do
      draft = Quote.start(client: @client)
      assert_equal "Renamed Billing", draft.details.business.name
      assert_equal "Maria Gomez", draft.details.client_name

      @quote.reload.revise!(by: @owner)
      assert_equal "Renamed Billing", @quote.details.business.name, "the revision being prepared previews as it will go"
      assert_equal "Oakline Lawn", @quote.details(live: false).business.name, "its client page still shows what was sent"
      @quote.mark_sent!(by: @owner, channel: "link")
      assert_equal "Renamed Billing", @quote.reload.details.business.name
      assert_equal [ "77 New St, Austin" ], [ @quote.details.property_lines.join(", ") ]
    end
  end

  test "documents sent before snapshots existed read the live records" do
    as_business(@business) { @quote.update_columns(sent_details: {}) }
    edit_everything
    get client_link_path(@quote_link.token)
    assert_includes response.body, "Renamed Billing"
    assert_includes response.body, "Maria Gomez"
  end

  test "erasing the client empties the client's details from the snapshot" do
    as_business(@business) { ClientErasure.new(@client, by: @owner).erase! }
    as_business(@business) do
      quote = Quote.find(@quote.id)
      assert_equal({}, quote.sent_details["client"])
      assert_equal ClientErasure::NAME, quote.details.client_name
      assert_equal [ ClientErasure::ADDRESS ], quote.details.property_lines.first(1), "the erased property, as everywhere else"
    end
  end
end
