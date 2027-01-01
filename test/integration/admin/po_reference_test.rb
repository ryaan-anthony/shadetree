require "test_helper"

# #656 (04-clients D2): an optional "PO / reference" on quotes, jobs and invoices: typed on the
# quote, copied to its jobs and their invoices, shown to the client, and exported.
class Admin::PoReferenceTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(auto_create_jobs: false)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Lakeview School District",
                              contact_methods_attributes: [ { kind: "email", value: "ap@example.com", send_invoices: true } ])
      quote = Quote.start(client:, created_by: users(:one))
      quote.sync_line_items([ { "key" => "c", "name" => "Monthly cleaning", "quantity" => "1", "unit_price" => "900" } ])
      quote.save!
      quote
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def link_to_page(document) = get client_link_path(as_business(@business) { document.client_link! }.token)

  test "typed on the quote, shown to the client, and copied to its job and the job's invoice" do
    get edit_admin_quote_path(@quote)
    assert_select "input[name='quote[po_reference]'][maxlength='60']"
    patch admin_quote_path(@quote), params: { quote: { lock_version: @quote.lock_version, po_reference: "  PO 4471  " } }, as: :turbo_stream
    assert_equal "PO 4471", as_business(@business) { @quote.reload.po_reference }

    as_business(@business) { @quote.mark_sent!(by: users(:one), channel: "link") }
    link_to_page @quote
    assert_select ".quote-doc-meta", /PO \/ reference\s*PO 4471/

    as_business(@business) { @quote.update_columns(status: "approved") }
    job = as_business(@business) { Job.from_quote!(@quote.reload, picks: { @quote.line_items.sole.id => "1" }) }
    assert_equal "PO 4471", job.po_reference
    get admin_job_path(job)
    assert_select ".page-lede", /PO \/ reference PO 4471/

    # A new PO for this job: its invoice takes the job's.
    patch admin_job_path(job), params: { job: { lock_version: job.lock_version, po_reference: "PO 5000" } }
    invoice = as_business(@business) do
      job.reload.complete!(by: users(:one))
      Invoice.from_job!(job.reload).tap { _1.mark_sent!(by: users(:one), channel: "link") }
    end
    assert_equal "PO 5000", invoice.po_reference
    link_to_page invoice
    assert_select ".quote-doc-meta", /PO \/ reference\s*PO 5000/
    assert_match "PO 5000", as_business(@business) { invoice.pdf_html }
  end

  test "a deposit from the quote takes its PO; an invoice from scratch has none, and staff can type one" do
    as_business(@business) { @quote.update_columns(status: "approved", po_reference: "PO 4471") }
    deposit = as_business(@business) { Invoice.new(kind: "deposit", client: @quote.client, quote: @quote, currency: @quote.currency).tap { _1.valid? } }
    assert_equal "PO 4471", deposit.po_reference

    invoice = as_business(@business) { Invoice.start(client: @quote.client).tap(&:save!) }
    assert_nil invoice.po_reference
    patch admin_invoice_path(invoice), params: { invoice: { lock_version: invoice.lock_version, po_reference: "x" * 61 } }, as: :turbo_stream
    assert_response :unprocessable_content
    patch admin_invoice_path(invoice), params: { invoice: { lock_version: invoice.lock_version, po_reference: "REF-12" } }, as: :turbo_stream
    assert_equal "REF-12", as_business(@business) { invoice.reload.po_reference }
    get preview_admin_invoice_path(invoice)
    assert_select ".quote-doc-meta", /PO \/ reference\s*REF-12/
  end

  test "an invoice without one doesn't show the row" do
    invoice = as_business(@business) { Invoice.start(client: @quote.client).tap(&:save!) }
    get preview_admin_invoice_path(invoice)
    assert_select ".quote-doc-meta", text: /PO \/ reference/, count: 0
  end

  test "exports: PO / reference at the end of quotes, jobs and invoices; the invoice email at the end of clients" do
    as_business(@business) do
      @quote.update_columns(status: "approved", po_reference: "PO 4471")
      job = Job.from_quote!(@quote.reload, picks: { @quote.line_items.sole.id => "1" })
      job.complete!(by: users(:one))
      Invoice.from_job!(job.reload)
    end
    %w[quotes jobs invoices].each do |table|
      get download_admin_data_exports_path(table)
      rows = CSV.parse(response.body.delete_prefix("﻿"), headers: true)
      assert_equal "PO / reference", rows.headers.last, table
      assert_equal [ "PO 4471" ], rows.map { _1["PO / reference"] }.compact.uniq, table
    end
    get download_admin_data_exports_path("clients")
    rows = CSV.parse(response.body.delete_prefix("﻿"), headers: true)
    assert_equal [ "Invoices go to", "Don't text" ], rows.headers.last(2)
    assert_includes rows.map { _1["Invoices go to"] }, "ap@example.com"
  end
end
