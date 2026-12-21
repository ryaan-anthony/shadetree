require "test_helper"

# QTE-01: the quote builder.
class Admin::QuotesTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(quote_expiry_days: 30, quote_terms: "Due on completion.")
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
    @maria = client("Maria Lopez")
  end

  def client(name, exempt: false, business: @business)
    as_business(business) do
      Client.create!(display_name: name, tax_exempt: exempt, contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ],
                     properties_attributes: [ { address_line1: "#{name.length} Elm St", billing: true } ])
    end
  end

  def draft(for_client = @maria) = as_business(@business) { Quote.start(client: for_client) }

  # Reads a quote fresh, inside the business (reads outside one fail closed).
  def fresh(quote, &) = as_business(@business) { yield quote.reload }

  def builder_params(quote, lines: [], **fields)
    { quote: { lock_version: quote.lock_version, lines_present: "1", client: as_business(@business) { quote.client.uid },
               lines: lines.each_with_index.to_h { |line, index| [ index.to_s, line ] }, **fields } }
  end

  test "technicians can't create or view quotes" do
    quote = draft
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { get admin_quotes_path }
    assert_permission_matrix(owner: true, admin: true) { get edit_admin_quote_path(quote) }
    as_technician { get edit_admin_quote_path(quote) }
    assert_response :not_found, "QTE-07: Technicians reach only their own drafts from requests"
    assert_permission_matrix(owner: true, admin: true, technician: false) { post admin_quotes_path, params: { quote: { client: @maria.uid } } }
  end

  test "starting a quote from the picker or from a client page" do
    get new_admin_quote_path
    assert_select "input[type=hidden][name='quote[client]']"
    post admin_quotes_path, params: { quote: { client: @maria.uid } }
    quote = as_business(@business) { Quote.last }
    assert_redirected_to edit_admin_quote_path(quote)
    assert_equal [ "Q-0001", @maria ], fresh(quote) { [ _1.number, _1.client ] }

    assert_no_difference(-> { as_business(@business) { Quote.count } }, "a GET (or a hover prefetch) never creates a draft") do
      get new_admin_quote_path(client: @maria.uid)
    end
    assert_select "input[type=hidden][name='quote[client]'][value=?]", @maria.uid

    get admin_client_path(@maria)
    assert_select "form[action=?][method=post] input[name='quote[client]'][value=?]", admin_quotes_path, @maria.uid

    post admin_quotes_path, params: { quote: { client: "" } }
    assert_response :unprocessable_content
    assert_select ".error-text", /Choose a client/
  end

  test "the builder shows the draft with its defaults" do
    quote = draft
    get edit_admin_quote_path(quote)
    assert_select "h1", /Quote #{quote.number}/
    # The controller wraps the header, so the save status and Preview are in its scope.
    assert_select "[data-controller=quote-builder]" do
      assert_select "[data-quote-builder-target=status]"
      assert_select "a[data-action='quote-builder#preview']"
      assert_select "form#quote-builder[data-quote-builder-target=form]"
      # Totals and attachments stay inside the form, so their changes autosave.
      assert_select "form#quote-builder > aside #quote_totals"
      assert_select "form#quote-builder input[type=file][name='quote[attachments][]']"
    end
    assert_select "meta[name=turbo-cache-control][content=no-cache]"
    assert_select "#quote_terms", "Due on completion."
    assert_select "#quote_expires_on[value=?]", (@business.today + 30).iso8601 # the business's date, not UTC's
    assert_select "select#quote_property_select option[selected]", /Elm St/
    assert_select "template[data-quote-builder-target=template] input[name='quote[lines][NEW_INDEX][name]']"
    assert_select "#quote_totals", /Total.*\$0\.00/m
  end

  test "autosave saves the whole draft and answers with fresh totals" do
    as_business(@business) { TaxRate.create!(name: "State", percent: "6.25") }
    quote = draft
    patch admin_quote_path(quote), params: builder_params(quote, title: "Spring cleanup", tax_rates: [ "", "State|6.25" ],
      lines: [ { key: "k1", name: "Leaf cleanup", quantity: "1", unit_price: "180", taxable: "1" },
               { key: "k2", name: "Mulch", quantity: "2", unit_price: "40", taxable: "0" } ]), as: :turbo_stream
    assert_response :success
    assert_select "turbo-stream[action=replace][target=quote_totals]" do
      assert_select "template", /State \(6\.25%\).*\$11\.25.*Total.*\$271\.25/m
    end
    assert_select "turbo-stream[action=update][target=line-total-k2] template", "$80.00"
    assert_select "turbo-stream[target=quote_lock_version] template input[value='1']"
    assert_equal "1", response.headers["X-Lock-Version"]

    assert_equal [ "Spring cleanup", 27_125, %w[Leaf\ cleanup Mulch] ], fresh(quote) { [ _1.title, _1.total_cents, _1.line_items.map(&:name) ] }
    quote = fresh(quote) { _1 }

    patch admin_quote_path(quote), params: builder_params(quote, lines: [ { key: "k2", name: "Mulch", quantity: "3", unit_price: "40", taxable: "0" } ]), as: :turbo_stream
    assert_equal [ [ "Mulch", BigDecimal("3") ] ], fresh(quote) { |q| q.line_items.map { [ _1.name, _1.quantity ] } }
  end

  test "a save from a stale tab is refused, not merged" do
    quote = draft
    stale = quote.lock_version
    patch admin_quote_path(quote), params: builder_params(quote, title: "From tab one"), as: :turbo_stream
    patch admin_quote_path(quote), params: builder_params(quote, title: "From tab two").deep_merge(quote: { lock_version: stale }), as: :turbo_stream
    assert_response :conflict
    assert_select "turbo-stream[target=builder_banner] template", /changed in another tab/
    assert_equal "From tab one", fresh(quote, &:title)
  end

  test "a stale tab keeps what it typed on screen to copy (#590)" do
    quote = draft
    stale = quote.lock_version
    patch admin_quote_path(quote), params: builder_params(quote, title: "From tab one", lines: [ { key: "a", name: "Mow", quantity: "1", unit_price: "45" } ]), as: :turbo_stream
    tab_two = builder_params(quote, title: "From tab one", message: "Gate code is 4412.\nDog is friendly.", terms: "</textarea><script>alert(1)</script>",
                                    lines: [ { key: "a", name: "Mow", description: "Front and back", quantity: "1", unit_price: "45" } ])
    patch admin_quote_path(quote), params: tab_two.deep_merge(quote: { lock_version: stale }), as: :turbo_stream
    assert_response :conflict
    banner = css_select("turbo-stream[target=builder_banner] template").first.inner_html
    fragment = Nokogiri::HTML.fragment(banner)
    assert_equal [ "Message to client", "Terms", "Line 1 description" ], fragment.css("#unsaved-text dt").map(&:text), "only text the saved quote doesn't have"
    assert_equal "Gate code is 4412.\nDog is friendly.", fragment.css("#unsaved-text textarea").first.text.strip
    assert_empty fragment.css("script"), "typed text is escaped, never markup"
    assert_includes banner, "&lt;/textarea&gt;&lt;script&gt;"
    assert_equal "</textarea><script>alert(1)</script>", fragment.css("#unsaved-text textarea")[1].text.strip
    assert_match "Your unsaved text below will be gone", fragment.css("a").first["data-turbo-confirm"]
  end

  test "a stale tab can't overwrite line-only edits" do
    quote = draft
    lines = [ { key: "a", name: "Mow", quantity: "1", unit_price: "45" }, { key: "b", name: "Edge", quantity: "1", unit_price: "15" } ]
    patch admin_quote_path(quote), params: builder_params(quote, lines:), as: :turbo_stream
    stale = response.headers["X-Lock-Version"]

    tab_a = builder_params(quote, lines: [ lines[1].merge(name: "Edging (tab A)"), lines[0] ]).deep_merge(quote: { lock_version: stale })
    patch admin_quote_path(quote), params: tab_a, as: :turbo_stream
    assert_response :success
    assert_operator response.headers["X-Lock-Version"].to_i, :>, stale.to_i

    tab_b = builder_params(quote, lines: [ lines[0].merge(name: "Mow (tab B)"), lines[1] ]).deep_merge(quote: { lock_version: stale })
    patch admin_quote_path(quote), params: tab_b, as: :turbo_stream
    assert_response :conflict
    assert_equal [ "Edging (tab A)", "Mow" ], fresh(quote) { _1.line_items.map(&:name) }
  end

  test "invalid lines are explained and nothing is half-saved" do
    quote = draft
    patch admin_quote_path(quote), params: builder_params(quote, lines: [ { key: "k1", name: "Mowing", quantity: "1", unit_price: "lots" } ]), as: :turbo_stream
    assert_response :unprocessable_content
    assert_select "turbo-stream[target=builder_errors] template", /Mowing: Unit price is not a valid amount/
    assert_empty fresh(quote) { _1.line_items.to_a }
  end

  test "a negative quantity is explained and the totals stay as last saved, never negative (#493)" do
    quote = draft
    patch admin_quote_path(quote), params: builder_params(quote, lines: [ { key: "k1", name: "Mowing", quantity: "2", unit_price: "50" } ]), as: :turbo_stream
    assert_select "turbo-stream[target=quote_totals]", 1
    quote = fresh(quote, &:itself)
    patch admin_quote_path(quote), params: builder_params(quote, lines: [ { key: "k1", name: "Mowing", quantity: "-2", unit_price: "50" } ]), as: :turbo_stream
    assert_response :unprocessable_content
    assert_select "turbo-stream[target=builder_errors] template", /Mowing: Quantity can't be negative/
    assert_select "turbo-stream[target=quote_totals]", 0
    assert_select "turbo-stream[target=line-total-k1]", 0
    assert_equal 2, fresh(quote) { _1.line_items.first.quantity }
    # Very small quantities stay allowed.
    patch admin_quote_path(quote), params: builder_params(fresh(quote, &:itself), lines: [ { key: "k1", name: "Mowing", quantity: "0.001", unit_price: "50" } ]), as: :turbo_stream
    assert_response :ok
  end

  test "a fixed quote discount over the subtotal is said beside the box; the cap stays (#493)" do
    quote = draft
    lines = [ { key: "k1", name: "Mowing", quantity: "1", unit_price: "150" } ]
    patch admin_quote_path(quote), params: builder_params(quote, lines:, discount_kind: "amount", discount_value: "500"), as: :turbo_stream
    assert_response :ok
    assert_select "turbo-stream[target=discount_note] template", /more than the subtotal, so only \$150\.00 comes off/
    assert_equal 0, fresh(quote) { _1.totals.total.cents }
    get edit_admin_quote_path(quote)
    assert_select "#discount_note .error-text", /only \$150\.00 comes off/
    assert_select "#quote_discount_value[aria-describedby=discount_note]"

    patch admin_quote_path(quote), params: builder_params(fresh(quote, &:itself), lines:, discount_kind: "amount", discount_value: "100"), as: :turbo_stream
    assert_select "turbo-stream[target=discount_note] template .error-text", 0

    patch admin_quote_path(quote), params: builder_params(fresh(quote, &:itself), lines: [], discount_kind: "amount", discount_value: "100"), as: :turbo_stream
    assert_select "turbo-stream[target=discount_note] template", /nothing to take it off yet/
  end

  test "a failed save keeps nothing from the request: not the lines, not a good file sent with a bad one" do
    quote = draft
    upload = [ fixture_file_upload("logo.png", "image/png"), Rack::Test::UploadedFile.new(StringIO.new("not an image"), "image/gif", original_filename: "bad.gif") ]
    patch admin_quote_path(quote), params: builder_params(quote, attachments: upload, lines: [ { key: "k1", name: "Mowing", quantity: "1", unit_price: "10" } ])
    assert_response :unprocessable_content
    assert_select "#builder_errors", /bad\.gif must be a photo/
    fresh(quote) do |q|
      assert_not q.attachments.attached?
      assert_empty q.line_items.to_a
    end
  end

  test "what couldn't be read stays in the form to correct, and an impossible discount is an error, not a crash" do
    quote = draft
    patch admin_quote_path(quote), params: builder_params(quote, discount_kind: "percent", discount_value: "150",
                                                         lines: [ { key: "k1", name: "Mowing", quantity: "two", unit_price: "1x", discount_kind: "percent", discount_value: "120" } ])
    assert_response :unprocessable_content
    assert_select "#line-qty-k1[value=two][aria-invalid=true]"
    assert_select "#line-price-k1[value='1x']"
    assert_select "input[name='quote[discount_value]'][value='150']"
    assert_select "#builder_errors", /Discount percent must be less than or equal to 100/
  end

  test "after a client change, a property picked from the new client's list is kept" do
    quote = draft
    sam = as_business(@business) do
      client("Sam Okafor").tap { _1.properties.create!(address_line1: "77 Lake Rd") }
    end
    lake = as_business(@business) { sam.properties.find_by!(address_line1: "77 Lake Rd") }
    patch admin_quote_path(quote), params: builder_params(quote, property: lake.uid).deep_merge(quote: { client: sam.uid }), as: :turbo_stream
    assert_equal lake, fresh(quote, &:property)
  end

  # #495 (owner, 2026-12-01): with several properties nothing is guessed, and it can't go out
  # until one is chosen.
  test "a client with several properties: the quote starts on none and isn't sent until one is chosen" do
    lake = as_business(@business) { @maria.properties.create!(address_line1: "77 Lake Rd") }
    quote = draft
    assert_nil fresh(quote, &:property)
    as_business(@business) { quote.sync_line_items([ { "key" => "a", "name" => "Mowing", "quantity" => "1", "unit_price" => "50" } ]) && quote.save! }

    get edit_admin_quote_path(quote)
    assert_select "select#quote_property_select[aria-describedby=quote-property-choose] option[value='']", "Choose a property"
    assert_select "#quote-property-choose", /2 properties\. Choose the one this quote is for\./
    get property_options_admin_quotes_path(client: @maria.uid)
    assert_select "select#quote_property_select option[selected]", false

    assert_raises(ArgumentError) { as_business(@business) { quote.reload.mark_sent!(by: users(:one), channel: "link") } }
    get new_admin_quote_send_path(quote)
    assert_redirected_to edit_admin_quote_path(quote)
    assert_equal "Maria Lopez has more than one property. Choose the one this quote is for before sending.", flash[:alert]

    patch admin_quote_path(quote), params: builder_params(quote, property: lake.uid, lines: [ { key: "a", name: "Mowing", quantity: "1", unit_price: "50" } ])
    assert_equal lake, fresh(quote, &:property)
    get new_admin_quote_send_path(quote)
    assert_response :success
    get edit_admin_quote_path(quote)
    assert_select "select#quote_property_select option[value='']", false
    assert_select "#quote-property-choose", false
  end

  # #495: started before the client had an address; their one property is filled in on opening.
  test "a draft with no property takes the client's only property when the builder opens" do
    sam = as_business(@business) { Client.create!(display_name: "Sam Okafor", contact_methods_attributes: [ { kind: "phone", value: "5550100101" } ]) }
    quote = draft(sam)
    assert_nil fresh(quote, &:property)
    home = as_business(@business) { sam.properties.create!(address_line1: "9 Oak Ave") }
    get edit_admin_quote_path(quote)
    assert_equal home, fresh(quote, &:property)
    assert_select "select#quote_property_select option[selected]", /9 Oak Ave/
  end

  test "changing the client resets the property and the taxes when exemption differs" do
    as_business(@business) { TaxRate.create!(name: "State", percent: "6.25") }
    quote = draft
    church = client("Grace Church", exempt: true)
    # The form always sends the ticked rates; for the old client they were State.
    patch admin_quote_path(quote), params: builder_params(quote, property: fresh(quote) { _1.property.uid }, tax_rates: [ "", "State|6.25" ],
                                                         lines: [ { key: "k1", name: "Hedges", quantity: "1", unit_price: "100" } ])
                                                         .deep_merge(quote: { client: church.uid }), as: :turbo_stream
    assert_equal [ church, church.billing_property, [], 10_000 ], fresh(quote) { [ _1.client, _1.property, _1.tax_rates, _1.total_cents ] }
    assert_select "turbo-stream[action=replace][target=quote_tax_rates] template", /client is tax exempt/
    assert_select "turbo-stream[target=quote_tax_rates] template input[type=checkbox][checked]", false
    assert_select "turbo-stream[target=quote_property] template option[selected]", /Elm St/
  end

  test "quote discount, the explicit save button and the property options" do
    quote = draft
    patch admin_quote_path(quote), params: builder_params(quote, discount_kind: "percent", discount_value: "10",
                                                         lines: [ { key: "k1", name: "Mowing", quantity: "2", unit_price: "50" } ])
    assert_redirected_to edit_admin_quote_path(quote)
    assert_equal 9_000, fresh(quote, &:total_cents)

    get property_options_admin_quotes_path(client: @maria.uid)
    assert_select "turbo-frame#quote_property select option", 2
  end

  test "attachments: photos and PDFs, removable" do
    quote = draft
    patch admin_quote_path(quote), params: builder_params(quote, attachments: [ fixture_file_upload("logo.png", "image/png") ])
    assert_redirected_to edit_admin_quote_path(quote)
    file = fresh(quote) { _1.attachments.first }
    assert_equal "logo.png", file.filename.to_s
    follow_redirect!
    assert_select "#attachment-#{file.id}", /logo\.png/

    perform_enqueued_jobs { delete admin_quote_attachment_path(quote, file) }
    assert_not fresh(quote) { _1.attachments.attached? }
    assert StoredFilePurge.where(blob_id: file.blob_id, purge_at: 29.days.from_now..).exists?, "its stored copy waits 30 days (ADR 0033)"
  end

  test "preview as client shows what the client will see, without internal notes" do
    quote = draft
    patch admin_quote_path(quote), params: builder_params(quote, message: "Thanks!", internal_notes: "Gate code 1234",
                                                         lines: [ { key: "k1", name: "Mowing", quantity: "1", unit_price: "45" } ])
    get preview_admin_quote_path(quote)
    assert_select ".client-card", /Mowing.*\$45\.00.*Total/m
    assert_select "body", text: /Gate code 1234/, count: 0
    assert_select "body", /Thanks!/
  end

  # PLT-30 (owner, 2026-12-19): a draft previews as the client gets it, Approve and Decline inert,
  # with a bar back to the builder or on to Send; with no lines, Send says why it's off.
  test "a draft's preview has the client's buttons (inert) and a bar back to the quote or on to Send" do
    quote = draft
    get preview_admin_quote_path(quote)
    assert_select "#preview-bar #preview-back[href=?]", edit_admin_quote_path(quote), /Back to the quote/
    assert_select "#preview-bar button.btn-primary[disabled][aria-describedby=preview-send-why]", /Send quote/
    assert_select "#preview-send-why", "Add a line to send it."
    # Owner, 2026-12-21: the blue Preview banner is the bar: one strip, not two.
    assert_select "#preview-bar.banner-info[role=region][aria-label=Preview]", /Preview\. This is what your client sees/
    assert_select ".banner", { text: /Previews aren't counted/, count: 0 }

    patch admin_quote_path(quote), params: builder_params(quote, lines: [ { key: "k1", name: "Mowing", quantity: "1", unit_price: "45" } ])
    get preview_admin_quote_path(quote)
    assert_select "#preview-bar a#preview-send.btn-primary[href=?]", new_admin_quote_send_path(quote), /Send quote/
    assert_select "#quote-actions [inert]", /Approve/
    assert_select "#quote-actions [inert]", /Decline/
    get edit_admin_quote_path(quote)
    assert_select "a[href=?]:not([target])", preview_admin_quote_path(quote), /Preview as client/
  end

  test "deleting a draft" do
    quote = draft
    delete admin_quote_path(quote)
    assert_redirected_to admin_quotes_path
    assert_nil as_business(@business) { Quote.find_by(id: quote.id) }
  end

  test "another business's quotes are not reachable" do
    theirs = as_business(businesses(:two)) { Quote.start(client: client("Theirs", business: businesses(:two))) }
    assert_not_found_across_businesses { get edit_admin_quote_path(theirs) }
    assert_not_found_across_businesses { patch admin_quote_path(theirs), params: { quote: { title: "x" } } }
    assert_not_found_across_businesses { delete admin_quote_path(theirs) }
    assert_not_found_across_businesses { get preview_admin_quote_path(theirs) }
    post admin_quotes_path, params: { quote: { client: theirs.client.uid } }
    assert_response :unprocessable_content
  end

  test "#625: at the storage cap new files are refused, with the notice and its links" do
    quote = draft
    limit_storage!(@business, 100)
    patch admin_quote_path(quote), params: builder_params(quote, attachments: [ fixture_file_upload("logo.png", "image/png") ])
    assert_response :unprocessable_content
    assert_match /there isn(&#39;|')t room for this/i, response.body
    assert_not fresh(quote) { _1.attachments.attached? }

    Business.where(id: @business.id).update_all(storage_bytes_used: 100)
    get edit_admin_quote_path(quote)
    assert_select "#storage-full-notice", /Storage is full: photos and attachments use 100 Bytes of 100 Bytes/
    assert_select "#storage-full-notice a[href=?]", admin_storage_path
    assert_select "#storage-full-notice a[href=?]", admin_data_exports_path
    assert_select "#storage-full-notice a[href=?]", admin_plan_path
  end
end
