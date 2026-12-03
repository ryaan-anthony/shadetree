require "test_helper"

# #582 (owner, 2026-12-02: keep #505's tradeoff, add client-visible markers): revised quotes and
# invoices say so on the client page and in the email, an approval the business recorded says
# who recorded it, a removed payment shows on the invoice page (and is emailed when a receipt
# went out), and a priced line a technician adds on site tells the office.
class Client::ChangeMarkersTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(name: "Oakline Lawn", email: "office@oakline.example")
    @owner = users(:one)
    as_business(@business) do
      @client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      @quote = Quote.start(client: @client)
      @quote.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "1272" } ])
      @quote.save!
      @quote.mark_sent!(by: @owner, channel: "link")
      @invoice = Invoice.start(client: @client)
      @invoice.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "2544" } ])
      @invoice.save!
      @invoice.mark_sent!(by: @owner, channel: "link")
    end
  end

  def link_for(document) = as_business(@business) { document.reload.client_link! }

  def email_for(mailer, action, related:, kind:, **params)
    message = as_business(@business) { EmailMessage.create!(kind:, to: "maria@example.com", related:) }
    with_fake_pdf_renderer { mailer.with(business_id: @business.id, email_message_id: message.id, **params).public_send(action).message }
  end

  test "a quote sent again as a revision says it replaces the earlier version, on the page and in the email" do
    get client_link_path(link_for(@quote).token)
    assert_select "#revision-notice", false, "the first version says nothing"

    as_business(@business) do
      @quote.reload.revise!(by: @owner)
      @quote.mark_sent!(by: @owner, channel: "link")
    end
    get client_link_path(link_for(@quote).token)
    assert_select "#revision-notice", "Updated quote #{@quote.number} (revision 2). It replaces the earlier version."

    email = email_for(QuoteMailer, :sent, related: @quote, kind: "quote_sent", quote_id: @quote.id, link_id: link_for(@quote).id)
    assert_includes email.html_part.body.to_s, "Updated quote #{@quote.number} (revision 2). It replaces the earlier version."
    assert_includes email.text_part.body.to_s, "It replaces the earlier version."
    assert_equal "Updated quote #{@quote.number} from Oakline Lawn", email.subject
  end

  test "an invoice revised upward says what it is now and what it was" do
    as_business(@business) do
      @invoice.reload.revise!(by: @owner)
      @invoice.sync_line_items([ { "key" => "a", "id" => @invoice.line_items.first.id, "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "2756" } ])
      @invoice.save!
      @invoice.mark_sent!(by: @owner, channel: "link")
    end
    expected = "Updated invoice #{@invoice.number}: now $2,756.00. It was $2,544.00."
    get client_link_path(link_for(@invoice).token)
    assert_select "#revision-notice", expected

    email = email_for(InvoiceMailer, :sent, related: @invoice, kind: "invoice_sent", invoice_id: @invoice.id, link_id: link_for(@invoice).id)
    assert_includes email.html_part.body.to_s, expected
    assert_includes email.text_part.body.to_s, expected
    assert_equal "Updated invoice #{@invoice.number} from Oakline Lawn", email.subject
  end

  test "an approval the business recorded says who recorded it, not 'You're all set'" do
    as_business(@business) { @quote.reload.record_response!(:approve, by: @owner, signer_name: "Maria Lopez", message: "Said yes on the phone") }
    get client_link_path(link_for(@quote).token)
    assert_select ".banner-success", /This quote is approved\./
    assert_no_match "You're all set", response.body
    assert_select "#approval-recorded", /\AApproved by Maria Lopez, recorded by Oakline Lawn on \w{3} \d+, \d{4}\.\z/
    assert_includes as_business(@business) { Quote.find(@quote.id).pdf_html }, "recorded by Oakline Lawn on"
  end

  test "a client's own approval still thanks them" do
    link = link_for(@quote)
    post approve_client_quote_path(link.token), params: { version: as_business(@business) { @quote.reload.lock_version }, quote_response: { signer_name: "Maria Lopez", terms_accepted: "1" } }
    assert as_business(@business) { @quote.reload.approved? }
    get client_link_path(link.token)
    assert_select ".banner-success", /Thanks, Maria Lopez\. You're all set\./
    assert_select "#approval-recorded", false
  end

  test "a deleted payment shows on the invoice page; the client is emailed only if they'd had a receipt" do
    payment = as_business(@business) { @invoice.reload.record_payment!(by: @owner, amount: "500", received_on: @business.today, payment_method: "cash") }
    assert_no_enqueued_emails do
      as_business(@business) { @invoice.reload.delete_payment!(payment, by: @owner, reason: "Typo") }
    end
    get client_link_path(link_for(@invoice).token)
    assert_select "[id^=payment-removed-]", /A \$500\.00 cash payment for #{@invoice.number} was removed\./

    receipted = as_business(@business) { @invoice.reload.record_payment!(by: @owner, amount: "500", received_on: @business.today, payment_method: "cash") }
    as_business(@business) { EmailMessage.create!(kind: "payment_receipt", to: "maria@example.com", related: receipted, status: "sent") }
    assert_difference -> { as_business(@business) { EmailMessage.where(kind: "payment_removed").count } }, 1 do
      as_business(@business) { @invoice.reload.delete_payment!(receipted, by: @owner, reason: "Bounced check") }
    end
    message = as_business(@business) { EmailMessage.find_by!(kind: "payment_removed") }
    assert_equal "maria@example.com", message.to
    email = PaymentMailer.with(business_id: @business.id, email_message_id: message.id, invoice_id: @invoice.id,
                               payment: { "amount_cents" => 50_000, "currency" => "USD", "method" => "cash" }).removed
    assert_includes email.html_part.body.to_s, "A $500.00 cash payment for #{@invoice.number} was removed. $2,544.00 is left to pay."
    assert_equal "A payment on invoice #{@invoice.number} from Oakline Lawn was removed", email.subject
  end

  test "a technician adding a priced catalog service on site tells the office, on the job and by notification" do
    tech = member_with_role(:technician).tap { _1.update!(first_name: "Marcus") }
    job, visit = as_business(@business) do
      job = Job.create!(client: @client, title: "Trees")
      job.line_items.create!(name: "Tree removal", quantity: 1, unit_price: "100")
      visit = job.visits.new(scheduled_on: @business.today, timing: "exact", start_time: "09:00", duration_minutes: 60, assignee_ids: [ tech.id ]).tap { _1.schedule!(by: @owner) }
      CatalogItem.create!(name: "Stump grinding", unit: "visit", unit_price: "4134")
      [ job, visit ]
    end
    item = as_business(@business) { CatalogItem.find_by!(name: "Stump grinding") }

    sign_in tech
    post switch_admin_business_path, params: { business: @business.uid }
    post work_line_admin_my_visit_path(visit), params: { catalog_item: item.uid, quantity: "1" }
    assert_equal "Added Stump grinding.", flash[:notice]
    sign_out tech

    notification = as_business(@business) { Notification.where(kind: "site_line_priced").sole }
    assert_equal @owner, notification.user
    assert_equal "Marcus #{tech.last_name} added Stump grinding to #{job.number} on site".squish, notification.title.squish

    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_job_path(job)
    assert_select "#job-site-priced-lines", /Added on site at the price in Services & prices.*Stump grinding: 1 × \$4,134\.00.*by Marcus/m
  end

  test "a priced line added after an invoice went out is still listed; lines billed before aren't" do
    tech = member_with_role(:technician)
    job, visit, item = as_business(@business) do
      job = Job.create!(client: @client, title: "Trees")
      job.line_items.create!(name: "Tree removal", quantity: 1, unit_price: "100")
      visit = job.visits.new(scheduled_on: @business.today, timing: "exact", start_time: "09:00", duration_minutes: 60, assignee_ids: [ tech.id ]).tap { _1.schedule!(by: @owner) }
      [ job, visit, CatalogItem.create!(name: "Mulch", unit: "visit", unit_price: "40") ]
    end
    as_business(@business) { job.reload.add_site_line!(user: tech, by: tech, visit:, catalog_item: item, quantity: 1) }
    travel 1.minute
    as_business(@business) do
      invoice = Invoice.start(client: @client)
      invoice.sync_line_items([ { "key" => "a", "name" => "Mulch", "quantity" => "1", "unit_price" => "40" } ])
      invoice.save!
      InvoiceJob.create!(invoice:, job:)
      invoice.update_columns(status: "sent", sent_at: Time.current)
    end
    travel 1.minute
    stump = as_business(@business) { CatalogItem.create!(name: "Stump grinding", unit: "visit", unit_price: "4134") }
    as_business(@business) { job.reload.add_site_line!(user: tech, by: tech, visit:, catalog_item: stump, quantity: 1) }

    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_job_path(job)
    assert_select "#job-site-priced-lines li", 1
    assert_select "#job-site-priced-lines", /Stump grinding/
  end

  test "a sent quote's default subject keeps the name it was sent with" do
    @business.update!(name: "Renamed Co")
    assert_equal "Quote #{@quote.number} from Oakline Lawn", as_business(@business) { QuoteMailer.default_subject(@quote.reload) }
  end

  test "an unpriced line added on site needs no notice: the office prices it anyway" do
    tech = member_with_role(:technician)
    job, visit = as_business(@business) do
      job = Job.create!(client: @client, title: "Trees")
      visit = job.visits.new(scheduled_on: @business.today, timing: "exact", start_time: "09:00", duration_minutes: 60, assignee_ids: [ tech.id ]).tap { _1.schedule!(by: @owner) }
      [ job, visit ]
    end
    as_business(@business) { job.reload.add_site_line!(user: tech, by: tech, visit:, name: "Wasp nest", quantity: 1) }
    assert_empty as_business(@business) { Notification.where(kind: "site_line_priced").to_a }
  end
end
