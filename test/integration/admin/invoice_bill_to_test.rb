require "test_helper"

# #656 (CLI-01 R2, 04-clients D2): an invoice shows the client's billing address under "Bill to",
# apart from the property the work is at; a client with several emails chooses the one invoices
# and receipts go to.
class Admin::InvoiceBillToTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one)
    @business.update!(email: "office@example.com")
    @client = as_business(@business) do
      Client.create!(display_name: "Lakeview School District",
                     contact_methods_attributes: [ { kind: "email", value: "facilities@example.com", label: "Facilities" },
                                                   { kind: "email", value: "ap@example.com", label: "Accounts payable" } ],
                     properties_attributes: [ { label: "HQ", address_line1: "1 District Way", city: "Austin", billing: true },
                                              { label: "North Elementary", address_line1: "100 N School Rd", city: "Austin" } ])
    end
    @invoice = as_business(@business) do
      invoice = Invoice.start(client: @client, property: @client.properties.find_by!(label: "North Elementary"))
      invoice.sync_line_items([ { "key" => "a", "name" => "Monthly cleaning", "quantity" => "1", "unit_price" => "900", "taxable" => "0" } ])
      invoice.tax_rates = []
      invoice.save!
      invoice
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def meta = css_select(".quote-doc-meta").first.text

  test "Bill to has the billing address, apart from the property; it's kept as sent, on the page and the PDF" do
    get preview_admin_invoice_path(@invoice)
    assert_match(/Bill to\s*Lakeview School District\s*1 District Way\s*Austin.*\s*Property\s*100 N School Rd/, meta)

    as_business(@business) { @invoice.mark_sent!(by: users(:one), channel: "link") }
    as_business(@business) { @client.properties.find_by!(label: "HQ").update!(address_line1: "9 New Rd") }
    get client_link_path(as_business(@business) { @invoice.reload.client_link! }.token)
    assert_match "1 District Way", meta, "as it was sent"
    assert_no_match "9 New Rd", meta
    assert_match "1 District Way", as_business(@business) { @invoice.pdf_html }
  end

  test "an invoice sent before snapshots reads the live billing address, and its stored PDF follows it" do
    as_business(@business) do
      @invoice.update_columns(status: "sent", sent_at: 1.day.ago, sent_details: {})
      before = @invoice.reload.pdf_fingerprint
      @client.properties.find_by!(label: "HQ").update!(address_line1: "9 New Rd")
      assert_not_equal before, @invoice.reload.pdf_fingerprint
      assert_equal [ "9 New Rd", "Austin" ], @invoice.details.billing_lines
    end
  end

  test "without a billing address, Bill to is the name alone" do
    as_business(@business) { Property.where(client_id: @client.id).update_all(billing: false) }
    get preview_admin_invoice_path(@invoice)
    assert_match(/Bill to\s*Lakeview School District\s*Property\s*100 N School Rd/, meta)
  end

  test "the email marked Send invoices to gets the invoice and the receipt; only one can be marked" do
    ap = as_business(@business) { @client.contact_methods.find_by!(value: "ap@example.com") }
    get edit_admin_client_path(@client)
    assert_select "input[type=checkbox][name='client[contact_methods_attributes][1][send_invoices]'][data-exclusive-target=box]"
    assert_select "input[type=checkbox][name$='[send_invoices]']", 3, "on the two email rows and the new email row, not the phone's"

    patch admin_client_path(@client), params: { client: { contact_methods_attributes: { "0" => { id: ap.id, value: ap.value, send_invoices: "1" } } } }
    assert_redirected_to admin_client_path(@client)
    assert ap.reload.send_invoices
    get admin_client_path(@client)
    assert_select "li", /ap@example\.com\s*Accounts payable\s*Invoices/

    get new_admin_invoice_send_path(@invoice)
    assert_select "input[name='invoice_send[to]'][value='ap@example.com']"
    assert_equal "facilities@example.com", as_business(@business) { @client.reload.primary_email.value }, "everything else still goes to the first email"

    as_business(@business) { @invoice.mark_sent!(by: users(:one), channel: "link") }
    perform_enqueued_jobs do
      post admin_invoice_payments_path(@invoice), params: { send_receipt: "1", payment: { amount: "100", received_on: @business.today.iso8601, payment_method: "cash" } }
    end
    assert_equal [ "ap@example.com" ], ActionMailer::Base.deliveries.last.to

    facilities = as_business(@business) { @client.contact_methods.find_by!(value: "facilities@example.com") }
    patch admin_client_path(@client), params: { client: { contact_methods_attributes: { "0" => { id: facilities.id, value: facilities.value, send_invoices: "1" } } } }
    assert_response :unprocessable_content
    assert_match "Only one email can be the one invoices go to.", response.body
  end
end
