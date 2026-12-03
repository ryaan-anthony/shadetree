require "test_helper"

# #588: QA round 3's email copy pass: greetings for companies, what a final or progress invoice
# says about earlier bills, how to pay, no "Reply to this email" without a Reply-To, a reminder
# that doesn't repeat the street, right-to-left text, and the business's name as typed.
class EmailCopyTest < ActionMailer::TestCase
  include ActiveJob::TestHelper
  include PdfHelpers

  setup do
    @business = businesses(:one)
    @business.update!(name: "Prime Remodel Co.", email: "office@prime.example", phone: "555-380-0000", auto_create_jobs: false, timezone: "America/New_York")
    travel_to Time.utc(2026, 11, 23, 15)
  end

  def biz(&) = Tenancy.with_business(@business, &)

  def client(name = "Pat Lee", company: nil, **attributes)
    biz do
      Client.create!(display_name: name, company_name: company, contact_methods_attributes: [ { kind: "email", value: "pat@example.com" } ],
                     properties_attributes: [ { address_line1: "12 Oak St", city: "Asheville", region: "NC", billing: true } ], **attributes)
    end
  end

  def invoice_mail(invoice)
    link = biz { invoice.client_link! }
    with_fake_pdf_renderer do
      InvoiceMailer.with(business_id: @business.id, to: "pat@example.com", invoice_id: invoice.id, link_id: link.id, message: "").sent.deliver_now
    end
  end

  def approved_quote(client, price: "1000")
    biz do
      quote = Quote.start(client:, created_by: users(:one))
      quote.title = "Kitchen"
      quote.sync_line_items([ { "key" => "k", "name" => "Kitchen", "quantity" => "1", "unit_price" => price, "taxable" => "0" } ])
      quote.save!
      quote.update_columns(status: "approved")
      quote
    end
  end

  test "greetings: a person by first name, a company by its whole name, nobody by Hello" do
    values = ->(c, **opts) { MessageTemplate::Values.client(c, **opts) }
    body = "Hi {{client_first_name}},\n\nThanks."
    assert_equal "Hi Pat,\n\nThanks.", MessageTemplate.render(body, values.(client("Pat Lee")))
    assert_equal "Hi Stonecraft LLC,", MessageTemplate.render("Hi {{client_first_name}},", values.(client("Stonecraft LLC", company: "Stonecraft LLC")))
    assert_equal "Hi Gutter Pros,", MessageTemplate.render("Hi {{client_first_name}},", values.(client("Gutter Pros", company: "gutter pros")))
    assert_equal "Hi Prime Remodel Co.,", MessageTemplate.render("Hi {{client_first_name}},", values.(client("Prime Remodel Co.")))
    assert_equal "Hi Dana,", MessageTemplate.render("Hi {{client_first_name}},", values.(client("Dana Wu", company: "Stonecraft LLC"))), "a person at a company"
    assert_equal "Hello,\n\nThanks.", MessageTemplate.render(body, "client_first_name" => "")
    assert_equal "Hello,", MessageTemplate.render("Dear {{client_name}},", "client_name" => " ")
    assert_equal "Hi there, Pat", MessageTemplate.render("Hi there, {{client_first_name}}", values.(client("Pat Lee"))), "only an empty greeting changes"
    assert_equal "Hey, thanks\nHi, it's Ryan", MessageTemplate.render("Hey, thanks\nHi, it's Ryan", "client_first_name" => ""), "the owner's own words stay"
  end

  test "the footer says Reply to this email only with a Reply-To, without a double full stop" do
    biz { @invoice = Invoice.start(client: client).tap { _1.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100", "taxable" => "0" } ]); _1.tax_rates = []; _1.save!; _1.mark_sent!(by: users(:one), channel: "link") } }
    mail = invoice_mail(@invoice)
    assert_includes mail.text_part.body.to_s, "Reply to this email to reach Prime Remodel Co.\n"
    assert_not_includes mail.html_part.body.to_s + mail.text_part.body.to_s, "Co.."

    @business.update!(email: nil)
    mail = invoice_mail(biz { @invoice.reload })
    assert_nil mail.reply_to
    assert_no_match(/reply to this email/i, mail.html_part.body.to_s + mail.text_part.body.to_s)
    assert_includes mail.text_part.body.to_s, "To pay, or with any questions, call (555) 380-0000."
  end

  test "invoice emails say how to pay: the owner's instructions, or online" do
    @business.update!(payment_instructions: "Check to Prime Remodel, or Zelle to pay@prime.example.")
    biz { @invoice = Invoice.start(client: client).tap { _1.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100", "taxable" => "0" } ]); _1.tax_rates = []; _1.save!; _1.mark_sent!(by: users(:one), channel: "link") } }
    mail = invoice_mail(@invoice)
    text, html = mail.text_part.body.to_s, mail.html_part.body.to_s
    assert_includes text, "How to pay:\nCheck to Prime Remodel, or Zelle to pay@prime.example."
    assert_includes html, ">How to pay</p>"
    assert_includes html, ">View invoice</a>"
  end

  test "a progress invoice says it's a partial bill; the final one says what was already billed, not a credit" do
    quote = approved_quote(client)
    job = biz { Job.from_quote!(quote.reload, picks: { quote.line_items.sole.id => "1" }).tap { _1.update_columns(status: "in_progress") } }
    progress = biz do
      WorkBilling.bill_progress!(job, by: users(:one)).tap do |invoice|
        invoice.line_items.sole.update!(unit_price: "400")
        invoice.reload.save!
        invoice.mark_sent!(by: users(:one), channel: "link")
      end
    end
    text = invoice_mail(progress).text_part.body.to_s
    assert_includes text, "This is a partial bill for quote #{quote.number}. Left to bill after this one: $600.00."

    final = biz do
      job.reload.complete!(by: users(:one))
      Invoice.from_job!(job.reload, by: users(:one)).tap { _1.mark_sent!(by: users(:one), channel: "link") }
    end
    mail = invoice_mail(final)
    text = mail.text_part.body.to_s
    assert_includes text, "Already billed: $400.00 on #{progress.number}."
    assert_includes text, "Total for quote #{quote.number}: $1,000.00."
    assert_no_match(/credit/i, text + mail.html_part.body.to_s)
  end

  test "a reminder doesn't repeat the street the job's title already names, and lines up right-to-left text" do
    c = client
    visit = biz do
      job = Job.create!(client: c, property: c.properties.first, title: "Gutters at 12 Oak St")
      job.visits.new(scheduled_on: Date.new(2026, 11, 24), timing: "anytime", client_note: "سنصل في الصباح").tap { _1.schedule!(by: users(:one), notify_client: false) }
    end
    biz { MessageTemplate.create!(kind: "visit_reminder", subject: "Reminder from {{business_name}}", body: "مرحبا {{client_name}}") }
    perform_enqueued_jobs(only: ClientMailDeliveryJob) do
      VisitMailer.send_later(:reminder, business: @business, to: "pat@example.com", kind: "visit_reminder", related: visit.job, job_id: visit.job_id, visit_id: visit.id)
    end
    mail = ActionMailer::Base.deliveries.last
    assert_equal "Reminder from Prime Remodel Co.", mail.subject, "the business's name as typed"
    assert_includes mail.text_part.body.to_s, "Gutters at 12 Oak St - Asheville, NC\n"
    html = mail.html_part.body.to_s
    assert_includes html, "Gutters at 12 Oak St · Asheville, NC"
    assert_match(/<p style="[^"]*" dir="auto">مرحبا Pat Lee<\/p>/, html)
    assert_match(/dir="auto">سنصل في الصباح/, html)
    assert_includes mail.text_part.body.to_s, "Need to change it? Reply to this email or call (555) 380-0000."
  end

  test "subjects keep the business's name as the owner typed it" do
    @business.update!(name: "ACME gutters & SONS")
    biz { @invoice = Invoice.start(client: client).tap { _1.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100", "taxable" => "0" } ]); _1.tax_rates = []; _1.save!; _1.mark_sent!(by: users(:one), channel: "link") } }
    assert_equal "Invoice #{@invoice.number} from ACME gutters & SONS", biz { InvoiceMailer.default_subject(@invoice.reload) }
  end

  test "a company client's documents name it once" do
    details = biz { approved_quote(client("Stonecraft LLC", company: "Stonecraft LLC")).details }
    assert_nil details.client_company_line
    details = biz { approved_quote(client("Dana Wu", company: "Stonecraft LLC")).details }
    assert_equal "Stonecraft LLC", details.client_company_line
  end

  test "the account confirmation email says what it is, has a text part, and says to sign in after" do
    perform_enqueued_jobs { users(:unconfirmed).send_confirmation_instructions }
    mail = ActionMailer::Base.deliveries.last
    assert_equal "Confirm your email for Shadetree", mail.subject
    assert mail.text_part, "a plain-text part"
    assert_includes mail.text_part.body.to_s, "After you confirm, sign in with your email and password"
    assert_includes mail.html_part.body.to_s, "After you confirm, sign in with your email and password"
  end
end
