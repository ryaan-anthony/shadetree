require "test_helper"

# #520: a sent quote's or invoice's page has "Copy client link" beside View as client (owner,
# 2026-12-01). The link is copied in the browser, never opened, so no client view is recorded.
class Admin::ClientLinkCopyTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @quote, @invoice = as_business(@business) do
      maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      [ Quote.start(client: maria), Invoice.start(client: maria) ].each do |document|
        document.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180", "taxable" => "0" } ])
        document.tax_rates = []
        document.save!
      end
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def copy_button(link) = assert_select("[data-controller=clipboard]:has(input[type=hidden][value=?]) button#copy-client-link", client_link_url(link.token), text: "Copy client link")

  test "a sent quote and a sent invoice offer their link to copy, and showing it records no view" do
    { @quote => :admin_quote_path, @invoice => :admin_invoice_path }.each do |document, path|
      link = as_business(@business) do
        document.mark_sent!(by: users(:one), channel: "email", recipient: "maria@example.com")
        document.client_link!
      end
      get public_send(path, document)
      assert_response :success
      copy_button(link)
      assert_select "a", /View as client/
      fresh = as_business(@business) { link.reload }
      assert_equal [ 0, nil ], [ fresh.views_count, fresh.first_viewed_at ]
    end
  end

  test "a draft has no link to copy, and an unconfirmed account isn't shown one" do
    get edit_admin_quote_path(@quote)
    assert_select "#copy-client-link", 0

    link = as_business(@business) { @invoice.mark_sent!(by: users(:one), channel: "link").then { @invoice.client_link! } }
    unconfirmed = users(:unconfirmed)
    BusinessUser.create!(user: unconfirmed, business: @business, role: "admin", active: true)
    sign_in unconfirmed
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_invoice_path(@invoice)
    assert_select "#copy-client-link", 0
    assert_select "#copy-client-link-confirm", "Confirm your email address to see the link."
    assert_no_match link.token, response.body
  end

  test "a void invoice has no link to copy (its Send page is closed); a paid one keeps it" do
    as_business(@business) do
      @invoice.mark_sent!(by: users(:one), channel: "link")
      @invoice.client_link!
    end
    as_business(@business) { @invoice.update_columns(status: "paid") }
    get admin_invoice_path(@invoice)
    assert_select "#copy-client-link", 1
    as_business(@business) { @invoice.reload.void!(reason: "Billed twice", by: users(:one)) }
    get admin_invoice_path(@invoice)
    assert_select "#copy-client-link", 0
  end
end
