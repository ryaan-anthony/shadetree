require "test_helper"

# CLI-08: Add and Edit client in the country's address wording, autofill off on purpose, the
# only email locked as the one invoices go to, and the email under the phone in the list.
class Admin::ClientEntryTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
  end

  def as_owner
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def create_client(name = "Maria Lopez", business: @business, **attributes)
    as_business(business) { Client.create!(display_name: name, **attributes) }
  end

  def invoice_box(index) = "input[type=checkbox][name='client[contact_methods_attributes][#{index}][send_invoices]']"

  test "Add and Edit client are for the office" do
    client = create_client(contact_methods_attributes: [ { kind: "phone", value: "555-010-0100" } ])
    assert_permission_matrix(owner: true, admin: true, technician: false) { get new_admin_client_path }
    assert_permission_matrix(owner: true, admin: true, technician: false) { get edit_admin_client_path(client) }
  end

  test "the address uses the business's country and its wording, chosen from the supported countries" do
    as_owner
    get new_admin_client_path
    assert_select "select[name='client[properties_attributes][0][country]']" do
      assert_select "option", Country::SUPPORTED.size
      assert_select "option[selected][value=US]", "United States"
    end
    assert_select "label[for=client_properties_attributes_0_region]", /\AState \(optional\)\z/
    assert_select "label[for=client_properties_attributes_0_postal_code]", /\AZIP code \(optional\)\z/
    assert_select "[data-address-wording-labels-value*='\"CA\":[\"Province\",\"Postal code\"]']"

    @business.update!(country: "CA")
    get new_admin_client_path
    assert_select "select[name='client[properties_attributes][0][country]'] option[selected][value=CA]"
    assert_select "label[for=client_properties_attributes_0_region]", /\AProvince/
    assert_select "template[data-kind=property] select option[selected][value=CA]", 1, "Add property starts in the business's country too"
  end

  test "editing keeps a property's country, even one from before the select" do
    client = create_client(contact_methods_attributes: [ { kind: "phone", value: "555-010-0100" } ],
                           properties_attributes: [ { address_line1: "1 Rue Lafayette", country: "FR" }, { address_line1: "1 Calle Uno", country: "MX" } ])
    as_owner
    get edit_admin_client_path(client)
    assert_select "select[name='client[properties_attributes][0][country]'] option[selected][value=FR]"
    assert_select "label[for=client_properties_attributes_0_region]", /\ARegion/
    assert_select "select[name='client[properties_attributes][1][country]'] option[selected][value=MX]", "MX"
    assert_select "label[for=client_properties_attributes_1_region]", /\AState or region/, "a code with no wording of its own"

    properties = as_business(@business) { client.properties.order(:position, :id).to_a }
    patch admin_client_path(client), params: { client: { properties_attributes: { "0" => { id: properties.first.id, country: "GB" } } } }
    assert_equal %w[GB MX], as_business(@business) { client.properties.order(:position, :id).pluck(:country) }
  end

  test "email, phone and street keep autofill off, on purpose" do
    as_owner
    get new_admin_client_path
    assert_select "input[type=email][name$='[value]'][autocomplete=off]"
    assert_select "input[type=tel][name$='[value]'][autocomplete=off]"
    assert_select "input[name$='[address_line1]'][autocomplete=off]"
  end

  test "the only email shows as getting the invoices, locked, with a note" do
    as_owner
    get new_admin_client_path
    assert_select "#{invoice_box(0)}:not([checked]):not([disabled])", 1, "an empty email row isn't an email yet"
    assert_select "[data-only-email-target=note]:not([hidden])", false
    assert_select "template[data-kind=email] input[type=checkbox][name$='[send_invoices]']:not([disabled]):not([checked])", 1

    post admin_clients_path, params: { client: { display_name: "", contact_methods_attributes: { "0" => { kind: "email", value: "maria@example.com" } } } }
    assert_response :unprocessable_content
    assert_select "#{invoice_box(0)}[checked][disabled][data-only-email-target=box]"
    assert_select "input[type=hidden][name='client[contact_methods_attributes][0][send_invoices]'][value='0'][disabled]", 1, "locked, the 0 isn't sent either"
    assert_select "[data-only-email-target=note]:not([hidden])", "It's their only email, so invoices go here."

    client = create_client(contact_methods_attributes: [ { kind: "email", value: "ap@example.com" }, { kind: "email", value: "office@example.com", send_invoices: true } ])
    get edit_admin_client_path(client)
    assert_select "#{invoice_box(0)}:not([disabled]):not([checked])"
    assert_select "#{invoice_box(1)}[checked]:not([disabled])"
    assert_select "[data-only-email-target=note]:not([hidden])", false
    assert_select "[data-only-email-target=note][hidden]", 3, "the two emails and the Add email template"

    patch admin_client_path(client), params: { client: { contact_methods_attributes: { "1" => { id: as_business(@business) { client.contact_methods.find_by!(value: "office@example.com").id }, _destroy: "1" } } } }
    assert_equal "ap@example.com", as_business(@business) { client.reload.invoice_email.value }
    get edit_admin_client_path(client)
    assert_select "#{invoice_box(0)}[checked][disabled]", 1, "the one left is locked"
  end

  test "saving a client whose only email is flagged keeps the flag" do
    client = create_client(contact_methods_attributes: [ { kind: "email", value: "ap@example.com", send_invoices: true } ])
    as_owner
    get edit_admin_client_path(client)
    assert_select "#{invoice_box(0)}[checked][disabled]"
    email = as_business(@business) { client.contact_methods.first }
    # What the page sends: the locked box and its hidden "0" are both disabled, so neither goes.
    patch admin_client_path(client), params: { client: { company_name: "Lopez Rentals", contact_methods_attributes: { "0" => { id: email.id, kind: "email", value: "ap@example.com" } } } }
    assert_redirected_to admin_client_path(client)
    assert as_business(@business) { email.reload.send_invoices }
  end

  test "the list shows the primary email under the phone, in the table and the phone list" do
    both = create_client(contact_methods_attributes: [ { kind: "email", value: "maria@example.com" }, { kind: "phone", value: "555-010-0100" }, { kind: "email", value: "ap@example.com" } ])
    email_only = create_client("Ana Núñez", contact_methods_attributes: [ { kind: "email", value: "ana@example.com" } ])
    as_owner
    get admin_clients_path
    assert_select "tr#client-#{both.uid} td:nth-child(2)" do
      assert_select "a[href='tel:5550100100']", "555-010-0100"
      assert_select ".sub a[href='mailto:maria@example.com']", "maria@example.com"
      assert_select "a[href='mailto:ap@example.com']", false, "the primary email only"
    end
    assert_select "tr#client-#{email_only.uid} td:nth-child(2) a", 1, "an email alone isn't shown twice"
    assert_select "li#client-#{both.uid}-row", /555-010-0100\s*maria@example\.com/
    assert_select "li#client-#{email_only.uid}-row", text: /ana@example\.com.*ana@example\.com/m, count: 0
  end

  test "another business's clients and their emails never show in the list or open for editing" do
    theirs = create_client("Maria Theirs", business: businesses(:two),
                           contact_methods_attributes: [ { kind: "phone", value: "555-010-0199" }, { kind: "email", value: "theirs@example.com" } ])
    as_owner
    get admin_clients_path
    assert_no_match "theirs@example.com", response.body
    assert_not_found_across_businesses { get edit_admin_client_path(theirs) }
    assert_not_found_across_businesses { patch admin_client_path(theirs), params: { client: { properties_attributes: { "0" => { address_line1: "1 Main St", country: "CA" } } } } }
  end
end
