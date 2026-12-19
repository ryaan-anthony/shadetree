require "application_system_test_case"

# CLI-08 in a browser: the only email's locked invoices box as emails come and go, the address
# labels following the country, the address row at 1280 and 360 px, and the list's email.
class ClientEntrySystemTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    visit new_user_session_path
    sign_in_with_form(users(:one).email, "password123")
    assert_text "Home"
  end

  teardown { page.current_window.resize_to(1400, 1400) } # the browser is shared: later tests expect desktop width

  def invoice_boxes = all("input[type=checkbox][name$='[send_invoices]']")
  def note = "It's their only email, so invoices go here."

  test "the only email's invoices box is locked while it's the only one" do
    visit new_admin_client_path
    assert_field "Send invoices to this email", checked: false, disabled: false
    assert_no_text note # not on an empty email row
    first("input[type=email]").fill_in(with: "maria@example.com")
    assert_field "Send invoices to this email", checked: true, disabled: true
    assert_text note

    click_on "Add email"
    assert_text note # an empty second row doesn't count yet
    all("input[type=email]").last.fill_in(with: "ap@example.com")
    assert_no_text note
    assert_equal [ true, false ], invoice_boxes.map(&:checked?), "the first keeps the invoices until another is picked"
    assert invoice_boxes.none?(&:disabled?)
    invoice_boxes.last.check
    assert_not invoice_boxes.first.checked?

    click_on "Remove this email", match: :first
    assert_field "Send invoices to this email", checked: true, disabled: true
    assert_text note
  end

  test "removing a saved email leaves the other locked, and saving keeps the invoices there" do
    client = as_business(@business) do
      Client.create!(display_name: "Lopez Rentals", contact_methods_attributes: [ { kind: "email", value: "ap@example.com" }, { kind: "email", value: "office@example.com", send_invoices: true } ])
    end
    visit edit_admin_client_path(client)
    assert_no_text note
    click_on "Remove this email", match: :first
    assert_field "Send invoices to this email", checked: true, disabled: true
    assert_text note
    click_on "Save client"
    assert_text "Lopez Rentals saved."
    assert as_business(@business) { client.reload.contact_methods.find_by!(value: "office@example.com").send_invoices }, "the locked save keeps the flag"
  end

  test "the address reads in the chosen country's words, in line at 1280 px and stacked at 360 px" do
    page.current_window.resize_to(1280, 900)
    visit new_admin_client_path
    assert_select "Country", selected: "United States"
    assert_field "State (optional)"
    assert_field "ZIP code (optional)"
    tops = [ "City (optional)", "State (optional)", "ZIP code (optional)" ].map { find_field(_1).evaluate_script("this.getBoundingClientRect().top") }
    assert_equal 1, tops.uniq.size, "the boxes line up: #{tops}"

    select "Canada", from: "Country"
    assert_field "Province (optional)"
    assert_field "Postal code (optional)"

    page.current_window.resize_to(360, 740)
    visit new_admin_client_path
    city, state = [ "City (optional)", "State (optional)" ].map { find_field(_1).evaluate_script("this.getBoundingClientRect().top") }
    assert_operator state, :>, city, "stacked"
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, 360
  end

  test "the list shows the email under the phone at 1280 and 360 px" do
    as_business(@business) do
      Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "555-010-0100" }, { kind: "email", value: "maria@example.com" } ])
    end
    page.current_window.resize_to(1280, 900)
    visit admin_clients_path
    within("table") { assert_link "maria@example.com", href: "mailto:maria@example.com" }
    page.current_window.resize_to(360, 740)
    visit admin_clients_path
    within("ul.list") { assert_text "555-010-0100\nmaria@example.com" }
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, 360
  end
end
