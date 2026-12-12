require "test_helper"

# PAY-02: the client's invoice page through its link, the PDF (client and staff), files served
# through the link, the "being updated" page while it's revised, and the staff preview.
class Client::InvoicePageTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(email: "office@example.com", confirmed_email: "office@example.com", phone: "555-380-0000", timezone: "America/New_York")
    @invoice = as_business(@business) do
      TaxRate.create!(name: "State", percent: "6.25")
      maria = Client.create!(display_name: "Maria Lopez", company_name: "Lopez Rentals", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ],
                             properties_attributes: [ { address_line1: "12 Elm St", city: "Austin", billing: true } ])
      invoice = Invoice.start(client: maria)
      invoice.assign_attributes(title: "Spring cleanup", message: "Thanks for your business.", internal_notes: "Gate code 1234", terms: "Late fee after 30 days.")
      invoice.sync_line_items([
        { "key" => "a", "name" => "Leaf cleanup", "description" => "Front and back yards", "quantity" => "1", "unit_price" => "180", "taxable" => "1" },
        { "key" => "b", "name" => "Mulch", "quantity" => "4", "unit" => "bag", "unit_price" => "8.50", "taxable" => "1" }
      ])
      invoice.attach_files([ Rack::Test::UploadedFile.new(file_fixture("logo.png"), "image/png", original_filename: "yard.png") ])
      invoice.save!
      invoice.update_columns(status: "sent", sent_at: Time.current)
      invoice
    end
    @link = as_business(@business) { @invoice.client_link! }
  end

  def set_invoice(**attributes) = as_business(@business) { @invoice.update_columns(**attributes) }

  def sign_in_staff
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  test "shows what's owed and when, the document, and none of the internal notes" do
    get client_link_path(@link.token)
    assert_response :success
    assert_select ".client-card", /Amount due.*\$227\.38.*Due/m
    assert_select ".quote-doc-kicker", "Invoice #{@invoice.number}"
    assert_select ".quote-doc-title", "Spring cleanup"
    assert_select ".quote-doc-meta", /Maria Lopez.*Lopez Rentals.*12 Elm St.*Issued.*Due.*Status.*Unpaid/m
    assert_select ".quote-doc-message", "Thanks for your business."
    assert_select ".quote-doc-lines tbody tr", 2
    assert_select "#quote_totals", /Subtotal.*\$214\.00.*State \(6\.25%\).*\$13\.38.*Total.*\$227\.38/m
    assert_select ".quote-doc-terms", /Late fee after 30 days\./
    assert_select "img[alt=yard]"
    assert_select "a[href=?]", client_invoice_pdf_path(@link.token), /Download PDF/
    assert_select "a[href='tel:+15553800000']"
    assert_no_match "Gate code 1234", response.body
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_nil @link.expires_at, "an unpaid invoice's link doesn't run out"
  end

  test "#653: paid in full (on the spot), the page, the PDF and a later email show no due date" do
    as_business(@business) { @invoice.record_payment!(by: users(:one), amount: "227.38", received_on: @business.today, payment_method: "venmo") }
    get client_link_path(@link.token)
    assert_select ".quote-doc-meta", /Issued.*Status.*Paid/m
    assert_select ".quote-doc-meta dt", { text: "Due", count: 0 }
    assert_select "#amount-due", 0
    with_fake_pdf_renderer do |calls|
      get client_invoice_pdf_path(@link.token)
      assert_no_match(/<dt>Due<\/dt>/, calls.last[:html])
      mail = InvoiceMailer.with(business_id: @business.id, to: "maria@example.com", invoice_id: @invoice.id, link_id: @link.id, message: "").sent.deliver_now
      assert_no_match(/Due /, mail.text_part.body.to_s)
      assert_no_match(/Due /, mail.html_part.body.to_s)
    end
  end

  test "#519: the contact card has the Call and Email buttons, or says who to contact; it's never empty" do
    get client_link_path(@link.token)
    assert_select ".client-card #contact-business a[href='tel:+15553800000']"
    assert_select ".client-card #contact-business a[href='mailto:office@example.com']"

    @business.update!(phone: nil, email: nil)
    get client_link_path(@link.token)
    assert_select ".client-card #contact-business > p:first-child", "To pay, or with questions, contact #{@business.name}." # #492: once
    assert_select "#contact-business a", false

    @business.update!(plan_overrides: { "features" => { "locations" => true } })
    as_business(@business) { @invoice.update_columns(location_id: Location.create!(name: "North yard").id) }
    get client_link_path(@link.token)
    assert_select "#contact-business > p:first-child", "To pay, or with questions, contact #{@business.name} · North yard."
  end

  test "#514: the contact card shows the street address, the same lines as the PDF's letterhead, and no empty line without one" do
    get client_link_path(@link.token)
    assert_select "#contact-business #business-address", "Address: 123 Main St, New York, NY 10001"
    with_fake_pdf_renderer do |calls|
      get client_invoice_pdf_path(@link.token)
      assert_match %r{123 Main St<br>New York, NY 10001<br>}, calls.last[:html]
    end

    @business.update!(plan_overrides: { "features" => { "locations" => true } })
    as_business(@business) { @invoice.update_columns(location_id: Location.create!(name: "North yard", address_line1: "9 Mill Rd", city: "Albany", region: "NY").id) }
    get client_link_path(@link.token)
    assert_select "#business-address", "Address: 9 Mill Rd, Albany, NY"

    as_business(@business) { @invoice.location.update!(address_line1: nil, city: nil, region: nil) }
    get client_link_path(@link.token)
    assert_select "#business-address", false
  end

  test "#492: how to pay, in the owner's words, by the amount due and on the PDF; without them, who to contact" do
    get client_link_path(@link.token)
    assert_select "#amount-due #how-to-pay", "To pay, contact #{@business.name} below."

    @business.update!(payment_instructions: "Check to Test Business One.\nOr cash in person.")
    get client_link_path(@link.token)
    assert_select "#amount-due #how-to-pay p.font-semibold", "How to pay"
    assert_select "#amount-due #how-to-pay p.whitespace-pre-line", "Check to Test Business One. Or cash in person."
    assert_match "Check to Test Business One.\nOr cash in person.", response.body # its line breaks kept
    assert_select ".quote-doc #how-to-pay", false, "said once on the page, by the amount due"
    with_fake_pdf_renderer do |calls|
      get client_invoice_pdf_path(@link.token)
      assert_match %r{<h2>How to pay</h2>\s*<p>Check to Test Business One\.\nOr cash in person\.</p>}, calls.last[:html]
      # A stored file is made again when the words change.
      @business.update!(payment_instructions: "Bank transfer, details on request.")
      get client_invoice_pdf_path(@link.token)
      assert_equal 2, calls.size
      assert_match "Bank transfer, details on request.", calls.last[:html]
    end

    # Paid or void: nothing to pay, so nothing about paying.
    set_invoice(status: "paid", amount_paid_cents: @invoice.total_cents)
    get client_link_path(@link.token)
    assert_select "#how-to-pay", false
    set_invoice(status: "void", amount_paid_cents: 0)
    get client_link_path(@link.token)
    assert_select "#how-to-pay", false
  end

  test "#492: with no phone or email and no other way to pay, the page says who to contact once" do
    @business.update!(phone: nil, email: nil)
    get client_link_path(@link.token)
    assert_select "#amount-due #how-to-pay", false
    assert_select "#contact-who", "To pay, or with questions, contact #{@business.name}."
    assert_equal 1, response.body.scan("contact #{@business.name}").size + response.body.scan("Contact #{@business.name}").size
  end

  test "#492: paid and void PDFs don't depend on the how-to-pay words, so they aren't made again for them" do
    set_invoice(status: "paid", amount_paid_cents: @invoice.total_cents)
    before = as_business(@business) { @invoice.reload.pdf_fingerprint }
    @business.update!(payment_instructions: "Check or cash.")
    assert_equal before, as_business(@business) { Invoice.find(@invoice.id).pdf_fingerprint }
  end

  test "#491: an invoice link a signed-in member says is no longer active asks for nothing" do
    as_business(@business) { @link.revoke! }
    sign_in users(:one)
    post request_fresh_client_link_path(@link.token)
    assert_redirected_to client_link_path(@link.token)
    assert_match "so no request was sent", flash[:alert]
    assert_nil as_business(@business) { @link.reload.fresh_link_requested_at }
  end

  test "#491: someone signed in to the business sees a banner and isn't counted as a view" do
    sign_in users(:one)
    get client_link_path(@link.token)
    assert_select "#staff-viewer-banner", /You're signed in to #{@business.name}\. This is what your client sees\. Opening it here isn't counted as a view\./
    assert_select "#staff-viewer-banner a[href=?]", admin_invoice_path(@invoice), "Back to the invoice"
    assert_equal 0, as_business(@business) { @link.reload.views_count }
  end

  test "terms in the staff's words on the page and the PDF, for invoices already sent too (owner, 2026-11-22)" do
    set_invoice(payment_terms: "net_15", issued_on: @business.today, due_on: @business.today + 15)
    with_fake_pdf_renderer do |calls|
      get client_invoice_pdf_path(@link.token)
      # As if stored before the change (PDF version 1, "Net 15"): it isn't reused.
      as_business(@business) do
        old = @invoice.reload.pdf_fingerprint.sub(/\A#{Invoice::PDF_VERSION}:/, "1:")
        @invoice.update_columns(pdf_digest: Digest::SHA256.hexdigest(old))
      end
      get client_link_path(@link.token)
      assert_select ".quote-doc-meta", /Due.*Within 15 days/m
      assert_no_match "Net 15", response.body

      get client_invoice_pdf_path(@link.token)
      assert_equal 2, calls.size, "a file stored with the old wording is made again"
      assert_match "Within 15 days", calls.last[:html]
      assert_no_match "Net 15", calls.last[:html]

      set_invoice(payment_terms: "custom", due_on: @business.today + 14)
      get client_link_path(@link.token)
      assert_select ".quote-doc-meta", /Due.*14 days after it's issued/m
    end
  end

  test "overdue, partly paid, paid and void each say so" do
    set_invoice(due_on: @business.today - 2, issued_on: @business.today - 30)
    get client_link_path(@link.token)
    assert_select ".text-danger", /Overdue: was due/

    set_invoice(status: "partially_paid", amount_paid_cents: 10_000)
    get client_link_path(@link.token)
    assert_select ".client-card", /Balance due.*\$127\.38/m
    assert_select ".invoice-doc-balance", /Paid.*\$100\.00.*Balance due.*\$127\.38/m

    set_invoice(status: "paid", amount_paid_cents: 22_738)
    get client_link_path(@link.token)
    assert_select ".banner-success", /Paid in full/
    assert_select ".invoice-doc-balance", /Balance due.*\$0\.00/m

    set_invoice(status: "sent", amount_paid_cents: 0)
    get client_link_path(@link.token)
    assert_select ".invoice-doc-balance", 0, "with nothing paid, the total is what's due"

    set_invoice(status: "void", amount_paid_cents: 0)
    get client_link_path(@link.token)
    assert_select ".banner-info", /cancelled, so nothing is due/
    assert_select ".invoice-doc-balance", /Nothing due \(void\)/
  end

  test "a draft is never shown; while it's revised the page says it's being updated, without the edits" do
    set_invoice(status: "draft", revision: 2)
    as_business(@business) { @invoice.reload.update!(title: "Unfinished edit") }
    get client_link_path(@link.token)
    assert_response :success
    assert_select "h1", /is updating this invoice/
    assert_no_match "Unfinished edit", response.body
    get client_invoice_pdf_path(@link.token)
    assert_redirected_to client_link_path(@link.token)
    assert_equal 0, as_business(@business) { @link.reload.views_count }, "not a view of the invoice"

    set_invoice(revision: 1)
    get client_invoice_pdf_path(@link.token)
    assert_response :not_found
    get client_link_path(@link.token)
    assert_response :gone
  end

  test "files go through the link: a revoked link cuts them off, and only this invoice's files" do
    photo = as_business(@business) { @invoice.attachments_attachments.first }
    get client_link_path(@link.token)
    assert_select "img[src=?]", client_invoice_file_path(@link.token, photo, size: "web")
    get client_invoice_file_path(@link.token, photo)
    assert_response :redirect

    other = as_business(@business) do
      Invoice.start(client: @invoice.client).tap { _1.attachments.attach(io: file_fixture("logo.png").open, filename: "x.png", content_type: "image/png") }
    end
    assert_not_found_across_businesses { get client_invoice_file_path(@link.token, as_business(@business) { other.attachments_attachments.first }) }
    as_business(@business) { @link.revoke! }
    get client_invoice_file_path(@link.token, photo)
    assert_response :gone
  end

  test "the PDF: clients through their link (the stored file reused), staff from the invoice; technicians can't" do
    with_fake_pdf_renderer do |calls|
      2.times do
        get client_invoice_pdf_path(@link.token)
        assert_response :success
        assert_equal "application/pdf", response.media_type
        assert_match %(filename="Invoice #{@invoice.number}.pdf"), response.headers["Content-Disposition"]
      end
      assert_equal 1, calls.size, "the stored file is reused"
      assert_match "Invoice #{@invoice.number}", calls.first[:html]
      assert_match "$227.38", calls.first[:html]
      assert_no_match "Gate code 1234", calls.first[:html]

      set_invoice(status: "partially_paid", amount_paid_cents: 10_000)
      get client_invoice_pdf_path(@link.token)
      assert_equal 2, calls.size, "a payment changes the balance on it"
      assert_match "$127.38", calls.last[:html]

      sign_in_staff
      get admin_invoice_path(@invoice)
      assert_select "a[href=?]", pdf_admin_invoice_path(@invoice)
      get pdf_admin_invoice_path(@invoice)
      assert_response :success
      sign_out :user
      assert_permission_matrix(owner: true, admin: true, technician: false) { get pdf_admin_invoice_path(@invoice) }

      sign_in_staff
      theirs = as_business(businesses(:two)) do
        Invoice.start(client: Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ]))
      end
      assert_not_found_across_businesses { get pdf_admin_invoice_path(theirs) }
      assert_not_found_across_businesses { get preview_admin_invoice_path(theirs) }
    end
  end

  test "staff preview a draft as the client will see it; previews aren't views" do
    set_invoice(status: "draft", sent_at: nil)
    sign_in_staff
    get edit_admin_invoice_path(@invoice)
    assert_select "a[href=?]", preview_admin_invoice_path(@invoice), /Preview as client/
    get preview_admin_invoice_path(@invoice)
    assert_response :success
    assert_select ".banner", /Preview.*Back to the invoice/m
    assert_select ".quote-doc-title", "Spring cleanup"
    assert_select "a[href=?]", pdf_admin_invoice_path(@invoice)
    assert_equal 0, as_business(@business) { @link.reload.views_count }
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { get preview_admin_invoice_path(@invoice) }
  end

  test "voiding or discarding a revision puts back what the client was sent; the edits are never shown" do
    sign_in_staff
    post revise_admin_invoice_path(@invoice)
    edit = ->(title) do
      as_business(@business) do
        invoice = @invoice.reload
        invoice.update!(title:, message: "Unfinished note")
        invoice.sync_line_items([ { "key" => "z", "name" => "Draft-only line", "quantity" => "1", "unit_price" => "999" } ])
        invoice.attach_files([ Rack::Test::UploadedFile.new(file_fixture("logo.png"), "image/png", original_filename: "new.png") ])
        invoice.save!
      end
    end
    edit.("Unfinished edit")
    get edit_admin_invoice_path(@invoice)
    assert_select "form[action=?]", discard_revision_admin_invoice_path(@invoice)
    post discard_revision_admin_invoice_path(@invoice)
    assert_redirected_to admin_invoice_path(@invoice)
    invoice = as_business(@business) { @invoice.reload }
    assert_equal [ "sent", 1, "Spring cleanup", "Thanks for your business.", 22_738, [ "Leaf cleanup", "Mulch" ], [ "yard.png" ], 0 ],
                 [ invoice.status, invoice.revision, invoice.title, invoice.message, invoice.total_cents, as_business(@business) { invoice.current_line_items.map(&:name) },
                   as_business(@business) { invoice.saved_attachments.map { _1.filename.to_s } }, as_business(@business) { invoice.revisions.count } ]
    assert_equal "revision_discarded", as_business(@business) { invoice.events.last.kind }
    post discard_revision_admin_invoice_path(@invoice)
    assert_redirected_to admin_invoice_path(@invoice)
    assert_match "isn't being revised", flash[:alert]

    post revise_admin_invoice_path(@invoice)
    edit.("Unfinished again")
    patch void_admin_invoice_path(@invoice), params: { reason: "Sent in error" }
    assert_equal [ "void", "Spring cleanup" ], as_business(@business) { [ @invoice.reload.status, @invoice.title ] }
    sign_out :user
    get client_link_path(@link.token)
    assert_select ".quote-doc-title", "Spring cleanup"
    assert_no_match "Unfinished", response.body
    assert_no_match "Draft-only line", response.body
  end

  test "an invoice link reissued by staff still doesn't expire while it's unpaid" do
    sign_in_staff
    as_business(@business) { @link.update!(expires_at: nil) }
    post reissue_admin_client_link_path(@link)
    fresh = as_business(@business) { ClientLink.active.where(linkable: @invoice).order(:created_at).last }
    assert_not_equal @link.id, fresh.id
    assert_nil fresh.expires_at
    set_invoice(status: "paid", amount_paid_cents: 22_738)
    assert_in_delta 1.year.from_now, as_business(@business) { @invoice.reload.client_link_expires_at }, 1.minute
  end

  test "files: none while it's being revised, and each document's files only through its own route" do
    photo = as_business(@business) { @invoice.attachments_attachments.first }
    get client_quote_file_path(@link.token, photo)
    assert_response :not_found
    set_invoice(status: "draft", revision: 2)
    get client_invoice_file_path(@link.token, photo)
    assert_response :not_found
  end
end
