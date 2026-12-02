require "application_system_test_case"

# #520: Copy client link on a sent invoice copies the link, says so to screen readers too, and
# where the browser won't copy, shows the link selected to copy by hand.
class CopyClientLinkSystemTest < ApplicationSystemTestCase
  setup do
    @business = businesses(:one)
    @invoice, @link = Tenancy.with_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      job = Job.create!(client:, title: "Ants", line_items_attributes: [ { name: "Spraying", quantity: 1, unit_price: 40 } ])
      invoice = Invoice.from_job!(job.tap { _1.complete!(by: users(:one)) }, by: users(:one)).tap { _1.mark_sent!(by: users(:one), channel: "link") }
      [ invoice, invoice.client_link! ]
    end
    visit new_user_session_path
    sign_in_with_form(users(:one).email)
    assert_text "Home"
    visit admin_invoice_path(@invoice)
  end

  test "it copies the link and confirms" do
    page.execute_script("window.copied = null; Object.defineProperty(navigator, 'clipboard', { value: { writeText: (v) => { window.copied = v; return Promise.resolve() } } })")
    click_on "Copy client link"
    assert_button "Copied"
    assert_selector "[role=status]", text: "Copied", visible: :all
    assert_equal client_link_url(@link.token), page.evaluate_script("window.copied")
    assert_no_field "Link to copy"
  end

  test "where copying is refused, the link is shown, selected" do
    page.execute_script("Object.defineProperty(navigator, 'clipboard', { value: { writeText: () => Promise.reject(new Error('denied')) } }); document.execCommand = () => false")
    click_on "Copy client link"
    field = find_field("Link to copy", with: client_link_url(@link.token))
    assert_equal client_link_url(@link.token), page.evaluate_script("document.activeElement.value")
    assert field[:readonly]
    assert_selector "[role=status]", text: "Couldn't copy", visible: :all
  end
end
