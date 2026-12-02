require "test_helper"

# PAY-04: a client pays an invoice from its link through Stripe Checkout on the business's own
# account: the balance or (when allowed) a part of it; abandoned or failed starts change nothing;
# and nobody can pay when the business can't take payments, the client was erased or the
# business is suspended.
class Client::InvoicePaymentsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  setup do
    @business = businesses(:one)
    @gateway = use_fake_payment_gateway
    @invoice = as_business(@business) do
      @account = PaymentAccount.create!(account_id: "acct_test1", details_submitted: true, charges_enabled: true, payouts_enabled: true)
      maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      invoice = Invoice.start(client: maria)
      invoice.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "200", "taxable" => "0" } ])
      invoice.tax_rates = []
      invoice.save!
      invoice.mark_sent!(by: users(:one), channel: "link")
      invoice
    end
    @link = as_business(@business) { @invoice.client_link! }
  end

  def session_params = @gateway.calls_to(:create_checkout_session).last&.dig(2)

  def new_sent_invoice
    as_business(@business) do
      invoice = Invoice.start(client: @invoice.client)
      invoice.sync_line_items([ { "key" => "a", "name" => "X", "quantity" => "1", "unit_price" => "40", "taxable" => "0" } ])
      invoice.tax_rates = []
      invoice.save!
      invoice.mark_sent!(by: users(:one), channel: "link")
      [ invoice, invoice.client_link! ]
    end
  end

  test "#492: the owner's other ways to pay show below the Pay button, only when filled in" do
    get client_link_path(@link.token)
    assert_select "#pay-button"
    assert_select "#how-to-pay", false

    @business.update!(payment_instructions: "Or a check to Test Business One.")
    get client_link_path(@link.token)
    assert_select "#pay + #how-to-pay", /Other ways to pay\s*Or a check to Test Business One\./
  end

  test "#491: Pay stays on for someone signed in to the business, to take a card for the client, and the banner says so" do
    sign_in users(:one)
    get client_link_path(@link.token)
    assert_select "#staff-viewer-banner", /Pay works here if you're taking a card for your client\./
    assert_select "#pay-button"
    assert_equal 0, as_business(@business) { @link.reload.views_count }
  end

  test "the client pays the balance on Stripe Checkout and comes back to a thank-you page" do
    get client_link_path(@link.token)
    assert_select "#pay-button", /Pay \$200\.00/
    assert_select "#pay_amount", false, "part payments are off by default"
    assert_match %r{form-action 'self' https://checkout\.stripe\.com}, response.headers["Content-Security-Policy"]

    post client_invoice_pay_path(@link.token)
    assert_response :see_other
    assert_match %r{\Ahttps://checkout\.stripe\.com/c/pay/cs_test_}, response.location
    _, account_id, params = @gateway.calls_to(:create_checkout_session).last
    assert_equal "acct_test1", account_id, "a direct charge on the business's account"
    assert_equal 20_000, params[:line_items].first[:price_data][:unit_amount]
    assert_equal "#{client_invoice_paid_url(@link.token)}?session={CHECKOUT_SESSION_ID}", params[:success_url]
    assert_equal client_link_url(@link.token, payment: "cancelled"), params[:cancel_url]
    assert_equal "sent", as_business(@business) { @invoice.reload.status }, "nothing is recorded until Stripe confirms it"

    get client_invoice_paid_path(@link.token, session: "cs_test_1")
    assert_select "#payment-thanks", /will show it in a moment/
    as_business(@business) { @invoice.record_online_payment!(intent_id: "pi_1", amount_cents: 20_000, currency: "usd", checkout_id: "cs_test_1", method_detail: "Visa ending 4242") }
    get client_invoice_paid_path(@link.token, session: "cs_test_1")
    assert_select "#payment-thanks", /\$200\.00 paid on invoice .* with Visa ending 4242.*paid in full/m
    get client_link_path(@link.token)
    assert_select "#pay-button", false
  end

  test "coming back without paying, or Stripe failing, leaves the invoice as it was with a way to try again" do
    get client_link_path(@link.token, payment: "cancelled")
    assert_select "#payment-cancelled", /nothing was charged/
    assert_select "#pay-button"

    @gateway.fail_next!
    post client_invoice_pay_path(@link.token)
    assert_redirected_to client_link_path(@link.token)
    assert_match "nothing was charged", flash[:alert]
    assert_equal [ "sent", 0 ], as_business(@business) { @invoice.reload.then { [ _1.status, _1.amount_paid_cents ] } }
  end

  test "with part payments allowed the client picks an amount between the minimum and the balance" do
    @business.update!(online_partial_payments: true)
    get client_link_path(@link.token)
    assert_select "#pay_amount[value=?]", "200.00"
    assert_select "#pay_amount_help", /The full \$200\.00, or from \$1\.00, leaving at least \$1\.00 to pay/

    post client_invoice_pay_path(@link.token), params: { amount: "75.50" }
    assert_equal 7_550, session_params[:line_items].first[:price_data][:unit_amount]
    [ "0.50", "199.50", "200.01" ].each do |amount|
      post client_invoice_pay_path(@link.token), params: { amount: }
      assert_redirected_to client_link_path(@link.token)
      assert_match(/Enter the full \$200\.00, or \$1\.00 or more that leaves at least \$1\.00/, flash[:alert], amount)
    end
    post client_invoice_pay_path(@link.token), params: { amount: "lots" }
    assert_match(/Enter an amount like 50/, flash[:alert])
    assert_equal 1, @gateway.calls_to(:create_checkout_session).size

    @business.update!(online_partial_payments: false)
    post client_invoice_pay_path(@link.token), params: { amount: "10" }
    assert_equal 20_000, session_params[:line_items].first[:price_data][:unit_amount], "the full balance when part payments are off"
  end

  test "under 50¢ left can't be paid online, and a small balance can only be paid in full" do
    @business.update!(online_partial_payments: true)
    as_business(@business) { @invoice.record_payment!(by: users(:one), amount: Money.new(19_850, "USD"), received_on: @business.today, payment_method: "cash") }
    get client_link_path(@link.token)
    assert_select "#pay-button", /Pay \$1\.50/
    assert_select "#pay_amount", false, "no room for a part that leaves $1.00"
    as_business(@business) { @invoice.record_payment!(by: users(:one), amount: Money.new(110, "USD"), received_on: @business.today, payment_method: "cash") }
    get client_link_path(@link.token)
    assert_select "#pay-button", false
    assert_select "#pay-too-small", /under \$0\.50 can't be paid online/
    assert_equal "'self'", response.headers["Content-Security-Policy"][/form-action ([^;]+)/, 1], "no Checkout in the policy without Pay"
  end

  test "two tabs, or a double tap, share one Checkout page; another amount closes it first" do
    @business.update!(online_partial_payments: true)
    post client_invoice_pay_path(@link.token)
    first = response.location
    post client_invoice_pay_path(@link.token)
    assert_equal first, response.location, "the same page, not a second payment"
    assert_equal 1, @gateway.calls_to(:create_checkout_session).size

    post client_invoice_pay_path(@link.token), params: { amount: "50" }
    assert_equal [ [ :expire_checkout_session, "acct_test1", "cs_test_1" ] ], @gateway.calls_to(:expire_checkout_session)
    assert_equal 2, @gateway.calls_to(:create_checkout_session).size
    assert_equal 5_000, as_business(@business) { @invoice.reload.checkout_amount_cents }

    @gateway.completed_sessions << "cs_test_2"
    post client_invoice_pay_path(@link.token)
    assert_redirected_to client_link_path(@link.token)
    assert_match "already going through", flash[:alert]
    assert_equal 2, @gateway.calls_to(:create_checkout_session).size, "never a second payment while one completes"
  end

  test "recording a payment, voiding, revising or disconnecting closes the open Checkout page" do
    post client_invoice_pay_path(@link.token)
    assert_enqueued_with(job: ExpireCheckoutSessionJob, args: [ @invoice.id, "cs_test_1" ]) do
      as_business(@business) { @invoice.record_payment!(by: users(:one), amount: Money.new(1_000, "USD"), received_on: @business.today, payment_method: "cash") }
    end
    perform_enqueued_jobs(only: ExpireCheckoutSessionJob)
    assert_equal 1, @gateway.calls_to(:expire_checkout_session).size
    assert_nil as_business(@business) { @invoice.reload.checkout_session_id }

    voided, voided_link = new_sent_invoice
    post client_invoice_pay_path(voided_link.token)
    assert_enqueued_with(job: ExpireCheckoutSessionJob) { as_business(@business) { voided.reload.void!(reason: "Wrong client", by: users(:one)) } }

    other, other_link = new_sent_invoice
    post client_invoice_pay_path(other_link.token)
    assert_enqueued_with(job: ExpireCheckoutSessionJob) { as_business(@business) { other.reload.revise!(by: users(:one)) } }
    as_business(@business) { other.reload.discard_revision!(by: users(:one)) }

    post client_invoice_pay_path(other_link.token)
    session_id = as_business(@business) { other.reload.checkout_session_id }
    as_business(@business) { @account.disconnect!(reason: "owner") }
    assert_includes @gateway.calls_to(:expire_checkout_session), [ :expire_checkout_session, "acct_test1", session_id ]
    assert_nil as_business(@business) { other.reload.checkout_session_id }
  end

  test "no Pay when the account can't take charges, it's disconnected, or the invoice is paid or void" do
    as_business(@business) { @account.update!(charges_enabled: false) }
    get client_link_path(@link.token)
    assert_select "#pay-button", false
    post client_invoice_pay_path(@link.token)
    assert_match "can't be paid online", flash[:alert]

    as_business(@business) { @account.update!(charges_enabled: true, disconnected_at: Time.current, disconnected_reason: "owner") }
    get client_link_path(@link.token)
    assert_response :success
    assert_select "#pay-button", false
    assert_empty @gateway.calls_to(:create_checkout_session)
  end

  test "an erased client can't pay (INS-02), and a suspended business's links are unavailable (OPS-04)" do
    as_business(@business) { @invoice.client.update_columns(erased_at: Time.current) }
    post client_invoice_pay_path(@link.token)
    assert_match "can't be paid online", flash[:alert]

    as_business(@business) { @invoice.client.update_columns(erased_at: nil) }
    @business.suspend!(reason: "testing")
    post client_invoice_pay_path(@link.token)
    assert_response :gone
    assert_empty @gateway.calls_to(:create_checkout_session)
  end

  test "the staff preview shows the Pay button without a working form" do
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
    get preview_admin_invoice_path(@invoice)
    assert_select "#pay span.btn-brand[inert]", /Pay \$200\.00/ # a picture of the button, in the brand colour (PLT-14)
    assert_select "#pay form", false
  end

  test "owners and admins choose part payments, and see the platform fee only when there is one" do
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_payment_account_path
    assert_select "#platform-fee", /Stripe's card fees apply/
    assert_select "#platform-fee", { text: /Shadetree's fee/, count: 0 }
    patch admin_payment_account_path, params: { business: { online_partial_payments: "1" } }
    assert @business.reload.online_partial_payments?
    @business.plan.update!(platform_fee_bps: 50)
    get admin_payment_account_path
    assert_select "#platform-fee", /Shadetree's fee is 0\.5% of each online payment/
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { patch admin_payment_account_path, params: { business: { online_partial_payments: "0" } } }
  end
end
