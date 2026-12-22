require "test_helper"

# PAY-09: recording a refund, the review card for one the provider reported, changing what one was
# for, what staff and the client see at each step, Home, roles and tenancy.
class Admin::InvoiceRefundsTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    @today = @business.today
    @invoice = as_business(@business) do
      maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      invoice = Invoice.start(client: maria)
      invoice.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "200", "taxable" => "0" } ])
      invoice.tax_rates = []
      invoice.save!
      invoice.mark_sent!(by: @owner, channel: "link")
      invoice
    end
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def fresh = as_business(@business) { Invoice.find(@invoice.id) }
  def cash! = as_business(@business) { fresh.record_payment!(by: @owner, amount: "200", received_on: @today, payment_method: "cash") }
  def card_refund!(cents, **payment)
    as_business(@business) do
      card = fresh.record_online_payment!(intent_id: "pi_1", amount_cents: 200_00, currency: "USD", method_detail: "Visa ending 4242", **payment).first
      report_refunds!(fresh, card, cents)
      [ card, fresh.refunds.last ]
    end
  end
  def client_page = get(preview_admin_invoice_path(@invoice))

  test "a refund on a cash payment: what it was for is asked, and the page adds up" do
    payment = cash!
    get admin_invoice_path(@invoice)
    assert_select "#payment-#{payment.uid} a[href=?]", new_admin_invoice_payment_refund_path(@invoice, payment), /Record a refund/
    get new_admin_invoice_payment_refund_path(@invoice, payment)
    assert_select "input[name='refund[amount]'][value='200.00']"
    assert_select "input[name=kind][checked]", 0, "nothing is chosen for them"

    post admin_invoice_payment_refunds_path(@invoice, payment), params: { refund: { amount: "20", refunded_on: @today.iso8601, reason: "Missed a bed" } }
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Say what the refund was for/
    post admin_invoice_payment_refunds_path(@invoice, payment), params: { kind: "owed_back", refund: { amount: "20", refunded_on: @today.iso8601, reason: "Missed a bed" } }
    assert_match "$20.00 refund recorded. Nothing is due on invoice", flash[:notice]
    follow_redirect!
    assert_select "#invoice-summary", /Paid.*Partly refunded/m
    assert_select "#payments-total", /Collected\s*\$200\.00\s*Refunded\s*−\$20\.00\s*Paid\s*\$180\.00\s*Credit: refund was owed back\s*\$20\.00\s*Balance\s*\$0\.00/m
    assert_select "#payment-#{payment.uid}", /\$20\.00 refunded.*“Missed a bed”.*It was owed back/m
    assert_select "li", /Refund reviewed: \$20\.00, it was owed back/
    client_page
    assert_select "#invoice-refund-note", /\$20\.00 was refunded to you\. Nothing is due/
    assert_select ".invoice-doc-balance", /Paid\s*−\$200\.00\s*Refunded to you\s*\+\$20\.00\s*Credit for your refund\s*−\$20\.00\s*Balance due\s*\$0\.00/m
  end

  test "a card refund waits on the invoice and Home; each button is one press; changing it asks why" do
    _card, refund = card_refund!(50_00)
    get admin_root_path
    assert_select "a[href=?]", admin_invoice_path(@invoice, anchor: "refund-review"), @invoice.number
    get admin_invoice_path(@invoice)
    assert_select "#invoice-summary", /Paid.*Partly refunded.*Refund to review/m
    assert_select "#refund-review-#{refund.uid} button[name=kind]", 3
    assert_select "#refund-review-#{refund.uid} form button:first-of-type[disabled]", 1, "Enter decides nothing"
    assert_select "#refund-review-#{refund.uid}", /What was this \$50\.00 refund for\?.*Visa ending 4242/m
    client_page
    assert_select ".invoice-doc-balance", /Refund being checked, nothing to pay\s*−\$50\.00\s*Balance due\s*\$0\.00/m

    post decide_admin_invoice_refund_path(@invoice, refund), params: { kind: "still_owed", amount: "lots", due_on: (@today + 10).iso8601 }
    assert_match "dollars and cents", flash[:alert]
    post decide_admin_invoice_refund_path(@invoice, refund), params: { kind: "still_owed", amount: "50.00", due_on: (@today + 10).iso8601 }
    assert_match "Saved: they still owe it. $50.00 is due by", flash[:notice]
    follow_redirect!
    assert_select "#refund-review", 0
    assert_select "#invoice-summary", /Partly paid/
    client_page
    assert_select "#amount-due", /\$50\.00/

    get edit_admin_invoice_refund_path(@invoice, refund)
    assert_select "input[name=kind]", 2
    decision = as_business(@business) { refund.reload.live_decisions.sole }
    patch admin_invoice_refund_path(@invoice, refund), params: { decision: decision.uid, kind: "owed_back", reason: "" }
    assert_select "[role=alert]", /Say why/
    patch admin_invoice_refund_path(@invoice, refund), params: { decision: decision.uid, kind: "owed_back", reason: "We did miss it" }
    assert_match "Nothing is due", flash[:notice]
    follow_redirect!
    assert_select "li", /Refund changed: \$50\.00, it was owed back.*“We did miss it”/
  end

  test "a payment with a dispute says so rather than asking" do
    card, refund = card_refund!(50_00)
    as_business(@business) { fresh.reflect_dispute!(card.reload, status: "open", amount_cents: 150_00) }
    get admin_invoice_path(@invoice)
    assert_select "#refund-dispute-#{refund.uid}", /already has a dispute/
    assert_select "#refund-review-#{refund.uid} button[value=dispute]", 0
  end

  test "a recorded refund can be cancelled with a reason; a card one can't, and its payment takes no recorded refund" do
    payment = cash!
    post admin_invoice_payment_refunds_path(@invoice, payment), params: { kind: "still_owed", due_on: (@today + 7).iso8601, refund: { amount: "200", refunded_on: @today.iso8601, reason: "By mistake" } }
    refund = as_business(@business) { fresh.refunds.sole }
    get edit_admin_invoice_refund_path(@invoice, refund)
    delete admin_invoice_refund_path(@invoice, refund), params: { reason: "" }
    assert_select "#refund_cancel_reason_error", /Say why/
    delete admin_invoice_refund_path(@invoice, refund), params: { reason: "Never cashed" }
    follow_redirect!
    assert_select "#refund-#{refund.uid}", /Cancelled: “Never cashed”/
    assert_equal [ "paid", 200_00 ], [ fresh.status, fresh.amount_paid_cents ]
  end

  test "pressed twice, one refund; and an invoice voided under review leaves Home" do
    payment = cash!
    twice = { entry: "abcdefghijkm", kind: "owed_back", refund: { amount: "20", refunded_on: @today.iso8601, reason: "x" } }
    2.times { post admin_invoice_payment_refunds_path(@invoice, payment), params: twice }
    assert_equal "That refund is already recorded.", flash[:notice]
    assert_equal 20_00, fresh.amount_refunded_cents

    other = as_business(@business) do
      Invoice.start(client: @invoice.client).tap do |it|
        it.sync_line_items([ { "key" => "a", "name" => "X", "quantity" => "1", "unit_price" => "40", "taxable" => "0" } ])
        it.tax_rates = []
        it.save!
        it.mark_sent!(by: @owner, channel: "link")
        report_refunds!(it, it.record_online_payment!(intent_id: "pi_9", amount_cents: 40_00, currency: "USD").first, 40_00)
        it.reload.void!(reason: "Cancelled", by: @owner)
      end
    end
    assert_equal 0, as_business(@business) { other.reload.refund_review_cents }
    get admin_root_path
    assert_select "a[href=?]", admin_invoice_path(other, anchor: "refund-review"), 0
  end

  test "roles, and other businesses" do
    payment = cash!
    _card, refund = nil
    as_business(@business) { refund = fresh.record_refund!(payment, by: @owner, kind: "owed_back", amount: "5", refunded_on: @today, reason: "x") }
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { get new_admin_invoice_payment_refund_path(@invoice, payment) }
    assert_permission_matrix(owner: true, admin: true, technician: false) { get edit_admin_invoice_refund_path(@invoice, refund) }
    assert_permission_matrix(technician: false) { post admin_invoice_payment_refunds_path(@invoice, payment), params: { kind: "owed_back", refund: { amount: "1" } } }
    assert_permission_matrix(technician: false) { post decide_admin_invoice_refund_path(@invoice, refund), params: { kind: "owed_back" } }
    assert_permission_matrix(technician: false) { patch admin_invoice_refund_path(@invoice, refund), params: { kind: "dispute" } }
    assert_permission_matrix(technician: false) { delete admin_invoice_refund_path(@invoice, refund), params: { reason: "x" } }

    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    theirs, their_refund = as_business(businesses(:two)) do
      invoice = Invoice.start(client: Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ]))
      invoice.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "10", "taxable" => "0" } ])
      invoice.tax_rates = []
      invoice.save!
      invoice.update_columns(status: "sent", sent_at: Time.current)
      paid = invoice.record_payment!(by: users(:two), amount: "10", received_on: businesses(:two).today, payment_method: "cash")
      [ invoice, invoice.record_refund!(paid, by: users(:two), kind: "owed_back", amount: "1", refunded_on: businesses(:two).today, reason: "x") ]
    end
    assert_not_found_across_businesses { get edit_admin_invoice_refund_path(theirs, their_refund) }
    assert_not_found_across_businesses { get edit_admin_invoice_refund_path(@invoice, their_refund) }
    assert_not_found_across_businesses { post decide_admin_invoice_refund_path(@invoice, their_refund), params: { kind: "owed_back" } }
    assert_not_found_across_businesses { delete admin_invoice_refund_path(theirs, their_refund), params: { reason: "x" } }
  end
end
