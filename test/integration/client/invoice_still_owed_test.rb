require "test_helper"

# #644 (07-payments D5): a final invoice that credits progress billed earlier says what's still due
# on it, and the client's page, PDF and receipt give the total still owed on the work's open
# invoices. PAY-08's credit stays what the progress invoice charged.
class Client::InvoiceStillOwedTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(auto_create_jobs: false)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "email", value: "pat@example.com" } ])
      quote = Quote.start(client:, created_by: users(:one))
      quote.title = "Drain repair"
      quote.sync_line_items([ { "key" => "r", "name" => "Drain repair", "quantity" => "1", "unit_price" => "1000" } ])
      quote.save!
      quote.update_columns(status: "approved")
      quote
    end
  end

  # A $400 progress invoice (paid as given), then the $600 final that credits it.
  def bill(paid: nil)
    job = as_business(@business) { Job.from_quote!(@quote.reload, picks: { @quote.line_items.sole.id => "1" }).tap { _1.update_columns(status: "in_progress") } }
    as_business(@business) do
      early = WorkBilling.bill_progress!(job, by: users(:one))
      early.line_items.sole.update!(unit_price: "400")
      early.reload.save!
      early.mark_sent!(by: users(:one), channel: "link")
      early.record_payment!(by: users(:one), amount: paid, received_on: @business.today, payment_method: "cash") if paid
      job.reload.complete!(by: users(:one))
      final = Invoice.from_job!(job.reload, by: users(:one))
      final.mark_sent!(by: users(:one), channel: "link")
      [ early.reload, final.reload ]
    end
  end

  def visit(invoice) = get client_link_path(as_business(@business) { invoice.client_link! }.token)

  test "partly paid progress: the credit says what's still due, and the total still owed is on the page and PDF" do
    early, final = bill(paid: "150")
    assert_equal [ 600_00, 250_00 ], [ final.total_cents, early.balance.cents ]
    visit final
    assert_select ".quote-doc-totals .quote-totals-credit", /Credit from #{early.number} \(billed earlier; \$250\.00 of it still due\)\s*−\$400\.00/
    assert_select "#invoice-still-owed", /Progress invoice #{early.number}, due .*\$250\.00.*This invoice\s*\$600\.00.*Total still owed\s*\$850\.00/m
    assert_select "#amount-still-owed", /Total still owed with your other open invoices: \$850\.00/
    assert_select "#amount-still-owed a[href=?]", "#invoice-still-owed"

    html = as_business(@business) { final.pdf_html }
    assert_match "(billed earlier; $250.00 of it still due)", html
    assert_match "Total still owed", html

    # The stored PDF follows the earlier invoice's payments.
    before = as_business(@business) { final.pdf_fingerprint }
    as_business(@business) { early.record_payment!(by: users(:one), amount: "50", received_on: @business.today, payment_method: "cash") }
    assert_not_equal before, as_business(@business) { final.reload.pdf_fingerprint }

    # The earlier invoice lists the final as open too.
    visit early
    assert_select "#invoice-still-owed", /Invoice #{final.number}, due .*\$600\.00.*This invoice\s*\$200\.00.*Total still owed\s*\$800\.00/m
  end

  test "unpaid progress: all of it is still due" do
    early, final = bill
    visit final
    assert_select ".quote-totals-credit", /Credit from #{early.number} \(billed earlier; \$400\.00 of it still due\)/
    assert_select "#invoice-total-still-owed", "$1,000.00"
  end

  test "fully paid progress: the credit row is as before and nothing else is listed" do
    early, final = bill(paid: "400")
    visit final
    assert_select ".quote-totals-credit", /Credit from #{early.number}\s*−\$400\.00/
    assert_select ".quote-totals-credit", text: /still due/, count: 0
    assert_select "#invoice-still-owed", count: 0
    assert_select "#amount-still-owed", count: 0
    assert_equal [], as_business(@business) { final.owed_fingerprint }, "stored PDFs with nothing open stay as they are"
  end

  test "void invoices aren't listed, and a void one lists nothing" do
    early, final = bill
    as_business(@business) { final.void!(reason: "Billed by mistake", by: users(:one)) }
    visit early
    assert_select "#invoice-still-owed", count: 0
    visit final
    assert_select "#invoice-still-owed", count: 0
  end

  test "drafts aren't listed" do
    early, final = bill
    as_business(@business) do
      draft = Invoice.start(client: final.client)
      draft.assign_attributes(quote: @quote)
      draft.sync_line_items([ { "key" => "x", "name" => "Extra", "quantity" => "1", "unit_price" => "50" } ])
      draft.save!
      assert_equal [ early ], final.reload.other_open_invoices
      assert_equal [ final ], early.other_open_invoices
    end
  end

  test "the receipt after a partial payment gives the total still owed" do
    early, final = bill
    payment = as_business(@business) { final.record_payment!(by: users(:one), amount: "100", received_on: @business.today, payment_method: "cash") }
    mail = as_business(@business) { PaymentMailer.with(business_id: @business.id, to: "pat@example.com", payment_id: payment.id).receipt.deliver_now }
    [ mail.html_part, mail.text_part ].each do |part|
      body = part.body.to_s.gsub(/<[^>]+>/, "")
      assert_match "$500.00 left to pay", body
      assert_match "Total still owed, with #{early.number}: $900.00", body
    end
  end
end
