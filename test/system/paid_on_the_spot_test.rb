require "application_system_test_case"

# #653: paid at the door on a phone. The draft shows "Record a payment" beside Send (not under
# "…"), the methods trades use are there, and the client's page then shows no due date.
class PaidOnTheSpotSystemTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @business.update!(email: "office@example.com")
    @invoice = Tenancy.with_business(@business) do
      client = Client.create!(display_name: "Lou Baker", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      job = Job.create!(client:, title: "Mowing", line_items_attributes: [ { name: "Lawn mowing", quantity: 1, unit_price: 45 } ])
      Invoice.from_job!(job.tap { _1.complete!(by: users(:one)) }, by: users(:one))
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email)
    assert_text "Home"
    page.current_window.resize_to(360, 740) # signed in at desktop width: on a phone, Home is in the menu
  end

  teardown do
    page.current_window.resize_to(1400, 1400) # the browser is shared: later tests expect desktop width
  end

  test "Dale records a Venmo payment at the door from his phone" do
    visit edit_admin_invoice_path(@invoice)
    click_on "Record a payment"
    assert_selector "h1", text: "Record a payment"
    select "Venmo", from: "How they paid"
    click_on "Record payment"
    assert_text "is paid in full."
    assert_text "Payment recorded: $45.00, Venmo, received"
    assert_operator page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth"), :<=, 0, "nothing wider than the phone"

    link = Tenancy.with_business(@business) { @invoice.reload.client_link! }
    visit client_link_path(link.token)
    assert_text "Paid in full. Thank you!"
    within(".quote-doc-meta") { assert_no_text "Due" }
  end
end
