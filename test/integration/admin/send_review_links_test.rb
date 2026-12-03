require "test_helper"

# #580 review: while Shadetree checks a renamed business, no client link is handed out (Copy
# client link, the Send pages' copy boxes, Re-issue, a change order's Get the link), documents
# first sent meanwhile aren't shown on /c/ until the release, and the owner sees why on every page.
class Admin::SendReviewLinksTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(name: "Oakline Lawn", email: "office@oakline.example", auto_create_jobs: false)
    @owner = users(:one)
    as_business(@business) do
      @client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "email", value: "pat@example.com" } ])
      @before = build_quote("Before the rename")
      @before.mark_sent!(by: @owner, channel: "link")
      @invoice = Invoice.start(client: @client)
      @invoice.sync_line_items([ { "key" => "a", "name" => "Leaf cleanup", "quantity" => "1", "unit_price" => "180" } ])
      @invoice.save!
    end
    @before_link = as_business(@business) { @before.client_link! }
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def build_quote(title)
    Quote.start(client: @client, created_by: @owner).tap do |quote|
      quote.assign_attributes(title:)
      quote.sync_line_items([ { "key" => "t", "name" => "Tree removal", "quantity" => "1", "unit_price" => "100" } ])
      quote.save!
    end
  end

  def rename! = patch(admin_business_path, params: { business: { name: "Oakline Billing Dept" } })

  def send_email(quote) = post(admin_quote_send_path(quote), params: { channel: "email", quote_send: { to: "pat@example.com", subject: "Quote", message: "Hi" } })

  test "a rename that only tidies case, spacing or punctuation holds nothing" do
    patch admin_business_path, params: { business: { name: "oakline  lawn." } }
    assert_not @business.reload.send_review_pending?
    get admin_root_path
    assert_select "#send-review-banner", false
  end

  test "while held: no link anywhere, a lasting banner, and what was sent meanwhile waits on /c/" do
    rename!
    assert @business.reload.send_review_pending?
    get admin_root_path
    assert_select "#send-review-banner", /quick check after your business name changed/
    get edit_admin_business_path
    assert_select "#send-review-banner"

    draft = as_business(@business) { build_quote("During the hold") }
    send_email(draft)
    assert_match "Held for a quick check", flash[:notice]
    link = as_business(@business) { draft.reload.active_client_link }

    get admin_quote_path(draft)
    assert_select "#copy-client-link", false
    get admin_quote_path(@before)
    assert_select "#copy-client-link", false, "not even for a document sent before the rename"
    get new_admin_quote_send_path(draft)
    assert_select "input[aria-label='Link to the quote']", false
    post admin_quote_send_path(as_business(@business) { build_quote("Link") }), params: { channel: "link" }
    assert_equal Business::SEND_REVIEW_LINK_ALERT, flash[:alert]

    post admin_invoice_send_path(@invoice), params: { channel: "link" }
    assert_equal Business::SEND_REVIEW_LINK_ALERT, flash[:alert]
    assert as_business(@business) { @invoice.reload.draft? }

    post reissue_admin_client_link_path(link), headers: { "HTTP_REFERER" => admin_quote_url(draft) }
    assert_equal Business::SEND_REVIEW_LINK_ALERT, flash[:alert]
    assert_nil flash[:client_link_url]
    assert as_business(@business) { link.reload.usable? }, "the link isn't replaced"
    sign_out @owner

    get client_link_path(link.token)
    assert_response :success
    assert_select "#not-ready h1", "This page isn't ready yet"
    assert_no_match "Oakline", response.body
    get client_quote_pdf_path(link.token)
    assert_select "#not-ready"

    get client_link_path(@before_link.token)
    assert_select ".quote-doc-kicker", "Quote #{@before.number}"
    assert_select "title", /Oakline Lawn/, "sent before the rename: shown, with the name it was sent with"
    assert_no_match "Oakline Billing Dept", response.body

    @business.clear_send_review!
    get client_link_path(link.token)
    assert_select ".quote-doc-kicker", "Quote #{draft.number}"
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_root_path
    assert_select "#send-review-banner", false
  end

  test "a revision sent during the hold waits too" do
    rename!
    as_business(@business) do
      @before.reload.revise!(by: @owner)
      @before.mark_sent!(by: @owner, channel: "email")
    end
    get client_link_path(@before_link.token)
    assert_select "#not-ready"
  end

  test "a change order's Get the link is refused, and a change sent during the hold waits on /c/" do
    as_business(@business) { @before.reload.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone") }
    post admin_quote_change_orders_path(@before)
    order = as_business(@business) { @before.change_orders.reload.last }
    current = as_business(@business) { order.current_line_items.to_a }
    lines = current.each_with_index.to_h { |item, i| [ i.to_s, { "key" => item.key, "name" => item.name, "quantity" => item.quantity_for_form, "unit_price" => item.unit_price.to_s, "taxable" => "1" } ] }
    lines[current.size.to_s] = { "key" => "new1", "name" => "Stump grinding", "quantity" => "1", "unit_price" => "120", "taxable" => "1" }
    patch admin_quote_change_order_path(@before, order), params: { change_order: { lock_version: order.lock_version, lines_present: "1", lines: } }, as: :turbo_stream

    rename!
    post admin_quote_change_order_send_path(@before, order), params: { channel: "link" }
    assert_equal Business::SEND_REVIEW_LINK_ALERT, flash[:alert]
    assert_equal "draft", as_business(@business) { order.reload.status }

    post admin_quote_change_order_send_path(@before, order), params: { quote_send: { to: "pat@example.com", subject: "A change", message: "Hi" } }
    assert_equal "held", as_business(@business) { EmailMessage.where(kind: "quote_change_order").or(EmailMessage.where(related: @before)).order(:id).last.status }
    get new_admin_quote_change_order_send_path(@before, order)
    assert_select "input[aria-label='Link to the quote']", false
    get client_link_path(@before_link.token)
    assert_select "#not-ready"
  end
end
