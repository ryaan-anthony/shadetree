require "test_helper"

# PAY-01: invoices: numbering, terms and due dates, made from a job, a quote or from scratch,
# priced exactly like quotes, and their status rules.
class InvoiceTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @business.update!(timezone: "America/New_York", invoice_due_days: 15, invoice_terms: "Payment due within 15 days.")
    Current.business = @business
    @owner = users(:one)
    @maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ],
                            properties_attributes: [ { address_line1: "12 Elm St", billing: true } ])
    @rate = Pricing::TaxRate.new(name: "Sales tax", percent: "8.25")
  end

  teardown { Current.reset }

  def rows(*lines) = lines.each_with_index.map { |(name, qty, price), index| { "key" => "k#{index}", "name" => name, "quantity" => qty.to_s, "unit_price" => price.to_s, "taxable" => "1" } }

  def approved_quote
    quote = Quote.start(client: @maria)
    quote.tax_rate_list = [ @rate ]
    quote.set_discount("percent", "10")
    quote.sync_line_items(rows([ "Mowing", 2, "45" ], [ "Hedge trim", 1, "80" ]))
    quote.save!
    quote.update_columns(status: "approved")
    quote
  end

  test "a new invoice: the next number, today, and the business's terms and due days" do
    invoice = Invoice.start(client: @maria, created_by: @owner)
    assert_equal [ "INV-0001", "draft", @business.today, "net_15", @business.today + 15, "Payment due within 15 days." ],
                 [ invoice.number, invoice.status, invoice.issued_on, invoice.payment_terms, invoice.due_on, invoice.terms ]
    assert_equal "INV-0002", Invoice.start(client: @maria).number
    assert_equal @maria.primary_property, invoice.property
    assert_equal [ "created" ], invoice.events.map(&:kind)

    # #509: the business's usual days are their own terms, never "A date you choose" (owner, 2026-12-01)
    @business.update!(invoice_due_days: 14)
    usual = Invoice.start(client: @maria)
    assert_equal [ "net_14", @business.today + 14, "Within 14 days" ], [ usual.payment_terms, usual.due_on, usual.terms_label ]
    assert_equal [ "Due on receipt", "Within 7 days", "Within 14 days", "Within 15 days", "Within 30 days", "A date you choose" ],
                 Invoice.term_choices("net_14", "net_14").map(&:first)
    assert_equal "Within 15 days", Invoice.new(payment_terms: "net_15").terms_label
    assert_equal "Within 1 day", Invoice.term_label("net_1")
    usual.update!(payment_terms: "custom", due_on: usual.issued_on + 14)
    assert_equal "14 days after it's issued", usual.terms_label, "#289: a chosen date says how long, not 'Custom date'"
    %w[net_0 net_014 net_366 net_x weekly].each do |terms|
      usual.payment_terms = terms
      assert_not usual.valid?, terms
    end
  end

  test "terms set the due date from the issue date; a custom date keeps its distance from it, but not before it" do
    invoice = Invoice.start(client: @maria)
    invoice.update!(issued_on: Date.new(2026, 12, 1), payment_terms: "net_30")
    assert_equal Date.new(2026, 12, 31), invoice.due_on
    invoice.update!(payment_terms: "due_on_receipt")
    assert_equal Date.new(2026, 12, 1), invoice.due_on
    invoice.update!(payment_terms: "custom", due_on: Date.new(2027, 1, 10))
    invoice.update!(issued_on: Date.new(2026, 12, 2))
    assert_equal Date.new(2027, 1, 11), invoice.reload.due_on, "a custom date moves with the issue date (Net 45 and the like)"
    invoice.update!(issued_on: Date.new(2026, 12, 5), due_on: Date.new(2027, 2, 1))
    assert_equal Date.new(2027, 2, 1), invoice.reload.due_on, "unless the date was chosen too"
    invoice.due_on = Date.new(2026, 11, 30)
    assert_not invoice.valid?
    assert_includes invoice.errors[:due_on], "can't be before the issue date"
  end

  test "from an approved quote: its lines, discount and taxes, so the same total; linked both ways" do
    quote = approved_quote
    invoice = Invoice.from_quote!(quote, by: @owner)
    assert_equal quote.total, invoice.total
    assert_equal [ "Mowing", "Hedge trim" ], invoice.line_items.map(&:name)
    assert_equal [ @rate ], invoice.tax_rate_list
    assert_equal [ invoice ], quote.invoices.to_a
    assert_equal({ "from" => "quote", "number" => quote.number }, invoice.events.first.data)

    quote.update_columns(status: "sent")
    assert_raises(Invoice::NotApproved) { Invoice.from_quote!(quote.reload) }
  end

  test "from a job: the job's items as they are now (with on-site changes), and the job's quote too; its work is billed once" do
    quote = approved_quote
    job = Job.from_quote!(quote)
    mulch = CatalogItem.create!(name: "Extra mulch", unit: "each", unit_price: "20", billed_as_used: true) # #642 (D2): the quote approved it as used
    quote.line_items.create!(key: "mulch", name: "Extra mulch", catalog_item: mulch, billed_as_used: true, quantity: 0, unit_price_cents: 20_00, position: 9)
    job.line_items.create!(name: "Extra mulch", catalog_item: mulch, quantity: 3, unit_price: "20", position: 9)
    job.save!
    job.reload.complete!(by: @owner)
    first = Invoice.from_job!(job.reload, by: @owner, discount: "all") # the quote's whole 10% now
    assert_equal [ "Mowing", "Hedge trim", "Extra mulch" ], first.line_items.map(&:name)
    assert_equal job.subtotal, first.subtotal, "the discount is the quote's, shared by PAY-08"
    assert_equal [ job, quote ], [ first.job, first.quote ]
    assert_raises(WorkBilling::Refused) { Invoice.from_job!(job) }
    assert_equal [ first ], job.invoices.order(:id).to_a
  end

  test "lines price exactly as on a quote: the same rows, the same totals" do
    quote = Quote.start(client: @maria)
    invoice = Invoice.start(client: @maria)
    [ quote, invoice ].each do |document|
      document.tax_rate_list = [ @rate ]
      document.set_discount("amount", "5")
      document.sync_line_items(rows([ "Mowing", "2.5", "45.10" ], [ "Bags", 3, "1.99" ]))
      document.save!
    end
    assert_equal [ quote.subtotal, quote.tax_cents, quote.total ], [ invoice.subtotal, invoice.tax_cents, invoice.total ]
    assert_equal quote.totals.lines.map(&:subtotal), invoice.totals.lines.map(&:subtotal)
  end

  test "balance, outstanding and overdue (a derived indicator, not a status)" do
    invoice = Invoice.start(client: @maria)
    invoice.sync_line_items(rows([ "Mowing", 1, "100" ]))
    invoice.update!(tax_rates: [], payment_terms: "net_7")
    assert_not invoice.outstanding?
    invoice.update_columns(status: "sent", amount_paid_cents: 2500)
    assert_equal Money.new(7500, "USD"), invoice.balance
    assert_not invoice.overdue?(invoice.due_on)
    assert invoice.overdue?(invoice.due_on + 1)
    invoice.update_columns(status: "paid")
    assert_not invoice.overdue?(invoice.due_on + 1)
  end

  test "a property, job or quote must be the invoice's client's" do
    other = Client.create!(display_name: "Sam", contact_methods_attributes: [ { kind: "phone", value: "5550100101" } ],
                           properties_attributes: [ { address_line1: "9 Oak Ave" } ])
    invoice = Invoice.start(client: @maria)
    invoice.property = other.properties.first
    invoice.quote = Quote.start(client: other)
    assert_not invoice.valid?
    assert_equal [ :property, :quote ], invoice.errors.attribute_names.sort
  end

  test "at most #{BuiltDocument::MAX_LINES} lines" do
    invoice = Invoice.start(client: @maria)
    invoice.sync_line_items((0..BuiltDocument::MAX_LINES).map { { "key" => "k#{_1}", "name" => "Line #{_1}" } })
    assert_not invoice.valid?
    assert_includes invoice.errors[:base], "This invoice can have at most #{BuiltDocument::MAX_LINES} lines."
  end

  test "from a job or quote, in that document's currency; an unapproved quote can't be billed" do
    job = Job.create!(client: @maria, property: @maria.primary_property, title: "Spring cleanup", currency: "CAD", line_items_attributes: [ { name: "Mowing", quantity: 1, unit_price: "50" } ])
    job.complete!(by: @owner)
    assert_equal "CAD", Invoice.from_job!(job).currency
    quote = approved_quote
    quote.update_columns(currency: "CAD")
    assert_equal "CAD", Invoice.from_quote!(quote.reload).currency
    quote.update_columns(status: "sent")
    assert_raises(Invoice::NotApproved) { Invoice.from_quote!(quote.reload) }
  end

  test "a client with an invoice can't be deleted (archive instead)" do
    assert @maria.deletable?
    Invoice.start(client: @maria)
    assert_not @maria.reload.deletable?
  end
end
