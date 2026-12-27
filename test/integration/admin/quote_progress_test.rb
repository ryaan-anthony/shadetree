require "test_helper"

# QTE-09: the staff quote page's Progress card (mark and undo "Not going ahead"), the job's
# Cancel choice, the list's "2 of 3 done", Partly done and Closed, the client's page (statuses,
# money, nothing internal), roles and tenancy.
class Admin::QuoteProgressTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(auto_create_jobs: false)
    @owner = users(:one)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.assign_attributes(title: "Yard work", internal_notes: "Gate code 1234")
      quote.sync_line_items([ { "key" => "t", "name" => "Tree removal", "quantity" => "10", "unit_price" => "100" },
                              { "key" => "g", "name" => "Gutters", "quantity" => "1", "unit_price" => "200" },
                              { "key" => "s", "name" => "Shed", "quantity" => "1", "unit_price" => "500" } ])
      quote.save!
      quote.update_columns(status: "approved")
      quote
    end
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def make(**quantities) = as_business(@business) { Job.from_quote!(@quote.reload, by: @owner, picks: quantities.to_h { |key, quantity| [ @quote.line_items.find_by!(key: key.to_s).id, quantity.to_s ] }) }
  def complete(job)
    as_business(@business) { job.reload.complete!(by: @owner) }
    job
  end
  def line(key) = as_business(@business) { @quote.line_items.find_by!(key:).reload }

  # Owner, 2026-12-22: the other way, the business is told before and after; nothing bills for it.
  test "dropping the last of the work says when the invoices gave too much of the discount" do
    as_business(@business) { @quote.update_columns(discount_kind: "percent", discount_percent: 10) }
    done = complete(make(t: 10, g: 1))
    as_business(@business) do
      invoice = Invoice.from_job!(done.reload, by: @owner)
      invoice.quote_discount_applied = @quote.reload.totals.discount.to_s
      invoice.save!
      invoice.reload.mark_sent!(by: @owner, channel: "link")
    end
    over = Money.new(@quote.totals.discount.cents - 120_00, "USD").format
    get admin_quote_path(@quote)
    assert_select "#drop-s-discount", "If none of this goes ahead, your invoices will have given Pat Lee #{over} too much of the quote's discount. Shadetree won't bill for it. You can, on a new invoice."
    assert_no_difference -> { as_business(@business) { Invoice.count } } do
      post admin_quote_not_going_ahead_path(@quote, key: "s")
    end
    assert_match "Your invoices gave Pat Lee #{over} too much of the quote's discount.", flash[:notice]
    get admin_quote_path(@quote)
    assert_select "#quote-progress-owed", 0
  end

  # #759 (owner, 2026-12-21): the last of the work, after an invoice that left the discount for later.
  test "dropping the last of the work says how much of the discount is then owed, and then shows it" do
    as_business(@business) { @quote.update_columns(discount_kind: "percent", discount_percent: 10) }
    get admin_quote_path(@quote)
    assert_select "#drop-s-discount", 0, "there's other work to take it"
    done = complete(make(t: 10, g: 1)) # $1,200 of it, billed at full price
    sent = as_business(@business) { Invoice.from_job!(done.reload, by: @owner).tap { _1.reload.mark_sent!(by: @owner, channel: "link") } }

    get admin_quote_path(@quote)
    assert_select "#drop-s-discount", "If none of this goes ahead, Pat Lee's invoice #{sent.number} will be $120.00 too high. Void it and bill again."

    job = make(s: 1) # the same if it's in a job, cancelled
    get admin_job_path(job)
    assert_select "#job-cancel #job-cancel-discount", /If its work isn't going ahead, .*\$120\.00/
    patch cancel_admin_job_path(job), params: { work: "rebook" }
    assert_equal "Job #{job.number} cancelled.", flash[:notice], "back to do: a later invoice takes it"

    post admin_quote_not_going_ahead_path(@quote, key: "s")
    assert_match "shows it. Pat Lee's invoice #{sent.number} is $120.00 too high. Void it and bill again.", flash[:notice]
    get admin_quote_path(@quote)
    assert_select "#quote-progress-owed", /Owed to the client\s*\$120\.00\s*#{sent.number} is \$120\.00 too high\. Void it and bill again\./
    get client_link_path(as_business(@business) { @quote.reload.client_link! }.token)
    assert_select "#quote-owed", /Owed back to you.*\+\$120\.00/m
    assert_select "#quote-progress-added-total", 0

    get admin_invoice_path(sent)
    assert_select "#invoice-owed", "$120.00 is owed to the client on #{@quote.number}. This invoice is $120.00 too high. Void it and bill again."

    delete admin_quote_not_going_ahead_path(@quote, key: "s") # cancelling its job says so too
    as_business(@business) { sent.reload.record_payment!(by: @owner, amount: sent.total.to_s, received_on: @business.today, payment_method: "cash") }
    get admin_quote_path(@quote)
    assert_select "#drop-s-discount", "If none of this goes ahead, you'll owe Pat Lee $120.00 of the quote's discount. Refund it to them."
    patch cancel_admin_job_path(make(s: 1)), params: { work: "not_going_ahead" }
    assert_match "cancelled. You owe Pat Lee $120.00 of the quote's discount. Refund it to them.", flash[:notice]
  end

  test "staff mark a line not going ahead with a note, and undo it, from the Progress card" do
    make(t: 6)
    get admin_quote_path(@quote)
    assert_select "#progress h2", "Progress"
    assert_select "#quote-done-count", "0 of 3 done"
    assert_select "#progress-line-t [data-work=to_do]", "To do", "an unbooked job's trees and the rest read as one"
    assert_select "form[action=?] input[name=quantity][value='4'][max='4.0']", admin_quote_not_going_ahead_path(@quote, key: "t")
    assert_select "#quote-progress-totals", /Approved\s*\$1,700\.00.*Still expected\s*\$1,700\.00/m

    post admin_quote_not_going_ahead_path(@quote, key: "s"), params: { note: "You're keeping the shed" }
    assert_redirected_to admin_quote_path(@quote, anchor: "progress")
    assert_equal [ 1, "You're keeping the shed" ], [ line("s").not_going_ahead_quantity.to_i, line("s").not_going_ahead_note ]
    follow_redirect!
    assert_select "#progress-line-s [data-work=not_going_ahead]", /Not going ahead.*You're keeping the shed/m
    assert_select "#quote-done-count", "1 of 3 done"
    assert_select "#quote-progress-totals", /Not going ahead\s*−\$500\.00.*Still expected\s*\$1,200\.00/m

    post admin_quote_not_going_ahead_path(@quote, key: "t"), params: { quantity: "5" }
    assert_equal "Tree removal: 4 of 10 to do, not 5.", flash[:alert]
    post admin_quote_not_going_ahead_path(@quote, key: "t"), params: { quantity: "lots" }
    assert_equal "Type how many, like 2 or 1.5.", flash[:alert]
    post admin_quote_not_going_ahead_path(@quote, key: "t"), params: { quantity: "1", note: "x" * 501 }
    assert_match "500 characters", flash[:alert]

    delete admin_quote_not_going_ahead_path(@quote, key: "s")
    assert_equal 0, line("s").not_going_ahead_quantity
    assert_equal "Shed is back to do.", flash[:notice]
    post admin_quote_not_going_ahead_path(@quote, key: "nope")
    assert_response :not_found
  end

  test "Owners, Admins and office roles mark work not going ahead; technicians and quote-only members can't" do
    assert_permission_matrix(owner: true, admin: true, technician: false) { post admin_quote_not_going_ahead_path(@quote, key: "s"), params: { quantity: "0.1" } }
    assert_permission_matrix(technician: false) { delete admin_quote_not_going_ahead_path(@quote, key: "s") }

    @business.update!(plan_overrides: { "features" => { "custom_roles" => true }, "limits" => { "team_members" => nil } })
    office = as_business(@business) { Role.create!(name: "Coordinator", permissions: %w[office]) }
    quoting = as_business(@business) { Role.create!(name: "Estimator", permissions: %w[quote_requests send_own_quotes]) }
    [ [ office, :redirect ], [ quoting, :forbidden ] ].each do |role, expected|
      user = User.create!(email: "#{role.name.downcase}@example.com", password: "password123", first_name: role.name, confirmed_at: Time.current)
      BusinessUser.create!(user:, business: @business, role: "custom", role_id: role.id)
      sign_in user
      post switch_admin_business_path, params: { business: @business.uid }
      post admin_quote_not_going_ahead_path(@quote, key: "g"), params: { quantity: "0" }
      assert_response expected, role.name
      sign_out user
    end
  end

  test "another business's quote lines aren't found" do
    theirs = as_business(businesses(:two)) do
      client = Client.create!(display_name: "Zed", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ])
      quote = Quote.create!(client:, title: "Theirs")
      quote.sync_line_items([ { "key" => "x", "name" => "Theirs", "quantity" => "1", "unit_price" => "10" } ])
      quote.save!
      quote.update_columns(status: "approved")
      quote
    end
    assert_not_found_across_businesses { post admin_quote_not_going_ahead_path(theirs, key: "x") }
    assert_not_found_across_businesses { delete admin_quote_not_going_ahead_path(theirs, key: "x") }
    assert_equal 0, as_business(businesses(:two)) { theirs.line_items.first.not_going_ahead_quantity }
  end

  test "cancelling a job asks what happens to its work" do
    job = make(t: 6)
    get admin_job_path(job)
    assert_select "#job-cancel-work input[name=work][value=rebook][checked]"
    assert_select "#job-cancel-work input[name=work][value=not_going_ahead][data-dependent-target=source]"
    assert_select "#job-cancel-work [data-dependent-target=field][data-dependent-hide] input[name=not_going_ahead_note]", 1, "the note shows only for Not going ahead"
    patch cancel_admin_job_path(job), params: { reason: "Client changed plans", work: "not_going_ahead", not_going_ahead_note: "Six trees stay" }
    assert_equal [ 4, 6, "Six trees stay" ], [ line("t").to_do_quantity.to_i, line("t").not_going_ahead_quantity.to_i, line("t").not_going_ahead_note ]
    patch reopen_admin_job_path(job)
    assert_match "marked not going ahead", flash[:alert]

    other = make(g: 1)
    patch cancel_admin_job_path(other), params: { reason: "Rain" }
    assert_equal 1, line("g").to_do_quantity, "Rebook later is the default"
  end

  test "the list shows 2 of 3 done, with Partly done and Closed tabs" do
    job = complete(make(t: 10, g: 1))
    get admin_quotes_path(filter: "partly_done")
    assert_select "#quote-#{@quote.uid}", /2 of 3 done/
    assert_select "a, button", /Partly done/
    get admin_quotes_path(filter: "closed")
    assert_select "#quote-#{@quote.uid}", 0

    post admin_quote_not_going_ahead_path(@quote, key: "s")
    get admin_quotes_path(filter: "closed")
    assert_select "#quote-#{@quote.uid}", /Closed/
    get admin_quotes_path(filter: "approved")
    assert_select "#quote-#{@quote.uid}", 0
    get admin_quote_path(@quote)
    assert_select "#quote-summary [data-status='quote:closed']", "Closed"
    assert_select "#progress", /Closed: all done or not going ahead/
    # A closed quote still bills its completed work.
    assert_select "form[action=?]", admin_quote_invoices_path(@quote)
    assert job
  end

  test "the client's page shows each line's status and the money, without job numbers, cancel reasons or internal notes" do
    trees = make(t: 6)
    day = @business.today + 1
    as_business(@business) { trees.visits.create!(scheduled_on: day, timing: "anytime", duration_minutes: 60) }
    gutters = complete(make(g: 1))
    cancelled = make(t: 2)
    as_business(@business) { cancelled.reload.cancel!(by: @owner, reason: "Neighbour complained", work: "not_going_ahead", note: "Two trees stay") }
    invoice = as_business(@business) { Invoice.from_job!(gutters.reload, by: @owner) }
    link = as_business(@business) { ClientLink.issue!(@quote) }
    sign_out @owner

    get client_link_path(link.token)
    assert_response :success
    assert_select "#quote-progress h2", "Where things stand"
    assert_select "#progress-t [data-work=booked]", /6\s*Booked for #{day.strftime(day.year == @business.today.year ? "%a, %b %-d" : "%a, %b %-d, %Y")}/
    assert_select "#progress-t [data-work=to_do]", /2\s*To do/
    assert_select "#progress-t [data-work=not_going_ahead]", /2\s*Not going ahead\s*“Two trees stay”/
    assert_select "#progress-g [data-work=done]", /Done/
    assert_select "#progress-g [data-work=billed]", 0, "a draft invoice isn't billed"
    assert_select "#quote-progress-totals", /Approved\s*\$1,700\.00.*Not going ahead\s*−\$200\.00.*Billed so far\s*\$0\.00.*Still expected\s*\$1,500\.00/m
    assert_select "#quote-progress", /Billed so far is what the invoices sent so far charged/
    assert_select "#quote-progress-count", "1 done · 2 to go"
    assert_no_match trees.number, response.body
    assert_no_match "Neighbour complained", response.body
    assert_no_match "Gate code", response.body

    as_business(@business) { invoice.reload.mark_sent!(by: @owner, channel: "link") }
    invoice_link = as_business(@business) { invoice.reload.client_link! }
    get client_link_path(link.token)
    assert_select "#progress-g [data-work=billed] a[href=?]", client_link_path(invoice_link.token), "Invoice #{invoice.number}"
    assert_select "#quote-progress-totals", /Billed so far\s*\$200\.00.*Still expected\s*\$1,300\.00/m
  end

  test "a closed quote's client page says so, and the PDF stays as approved" do
    complete(make(t: 10, g: 1))
    as_business(@business) { @quote.reload.drop_work!("s", note: "Keeping the shed", by: @owner) }
    link = as_business(@business) { ClientLink.issue!(@quote) }
    sign_out @owner
    get client_link_path(link.token)
    assert_select ".banner-success", /All the work on this quote is finished/
    assert_select ".quote-doc-meta", /Status\s*Closed/
    assert_select "#quote-progress-count", "2 done · 1 not going ahead", "the client's count keeps dropped work apart"
  end

  test "a quote closed with none of its work going ahead says so, not that it was done and billed" do
    %w[t g s].each { |key| as_business(@business) { @quote.reload.drop_work!(key, by: @owner) } }
    link = as_business(@business) { ClientLink.issue!(@quote) }
    sign_out @owner
    get client_link_path(link.token)
    assert_select ".banner-success", /This quote is closed.\s*None of its work is going ahead/
    assert_no_match "what was done and billed", response.body
  end

  # Answers from the query cache count too: whether identical queries share a cache entry depends on
  # their id lists' order, which isn't what this checks (a CI run once counted 45 against 46).
  test "the client's quote page costs the same queries however many lines, jobs and lines added on site it has" do
    count = lambda do |lines|
      quote = as_business(@business) do
        client = Client.create!(display_name: "Scale #{lines}", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
        items = lines.times.map { |i| CatalogItem.create!(name: "Service #{lines}-#{i}", unit: "each", unit_price: "10", taxable: true) }
        quote = Quote.start(client:, created_by: @owner)
        quote.set_discount("amount", "5")
        quote.sync_line_items(items.each_with_index.map { |item, i| { "key" => "l#{i}", "name" => item.name, "quantity" => "2", "unit_price" => "10", "catalog_item" => item.uid } })
        quote.save!
        quote.update_columns(status: "approved")
        quote.reload.line_items.each_slice(2) do |pair|
          job = Job.from_quote!(quote.reload, by: @owner, picks: pair.to_h { [ _1.id, "1" ] })
          job.reload.add_site_line!(user: @owner, by: @owner, quantity: 1, catalog_item: items.first)
        end
        quote
      end
      link = as_business(@business) { ClientLink.issue!(quote) }
      get client_link_path(link.token)
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get client_link_path(link.token) }
      assert_response :success
      queries
    end
    sign_out @owner
    assert_equal count.(4), count.(12), "4 lines and 12 take the same queries"
  end

  test "over-billing shows as its own row, not as work added (S5)" do
    as_business(@business) { @quote.update_columns(tax_rates: [ { "name" => "State", "percent" => "10" } ]); @quote.reload.save! }
    as_business(@business) { @quote.line_items.find_by!(key: "g").update!(taxable: false) }
    early = as_business(@business) { WorkBilling.bill_progress!(@quote.reload, by: @owner, percent: "50").tap { _1.mark_sent!(by: @owner, channel: "link") } }
    as_business(@business) { Invoice.from_job!(Job.find(make(t: 10).id).tap { _1.complete!(by: @owner) }, by: @owner).mark_sent!(by: @owner, channel: "link") }
    post admin_quote_not_going_ahead_path(@quote, key: "s")
    link = as_business(@business) { ClientLink.issue!(@quote) }
    sign_out @owner
    get client_link_path(link.token)
    assert_select "#quote-progress-totals" do
      assert_select "#quote-progress-added-total", 0, "nothing was added"
      assert_select "#quote-over-billed", /Over-billed.*\+\$275\.00/m
      assert_select "#quote-still-expected", "$100.00"
    end
    get client_link_path(as_business(@business) { early.client_link! }.token)
    assert_select "#invoice-progress-summary", /Changes since the quote\s*−\$550\.00.*Over-billed, owed back if no later bill can take it off\s*\+\$275\.00.*Left to bill\s*\$100\.00/m
  end
end
