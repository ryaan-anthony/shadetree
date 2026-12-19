require "test_helper"

# #585: archiving, erasing or moving something open work depends on says what it touches first.
class Admin::OpenWorkWarningsTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    as_business(@business) do
      @maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      @gutters = CatalogItem.create!(name: "Gutter cleaning", unit: "each", unit_price: "100")
    end
  end

  def quote(client = @maria, status: "sent")
    as_business(@business) do
      Quote.start(client:).tap do |quote|
        quote.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ])
        quote.save!
        quote.update_columns(status:, sent_at: (Time.current unless status == "draft"))
      end
    end
  end

  def job(**attrs) = as_business(@business) { Job.create!(client: @maria, title: "Gutters", **attrs) }

  test "archiving a client with open work says what it touches first, and still archives" do
    get admin_client_path(@maria)
    assert_select "form[action='#{archive_admin_client_path(@maria)}'][data-turbo-confirm]", 0, "nothing open, nothing to say"

    job
    quote
    quote
    quote(status: "approved")
    as_business(@business) { Job.create!(client: @maria, title: "Done").update_columns(status: "completed") }
    get admin_client_path(@maria)
    assert_select "form[action='#{archive_admin_client_path(@maria)}'][data-turbo-confirm=?]",
                  "Maria Lopez has 1 open job and 2 sent quotes. Archive anyway? Their open work stays as it is."
    assert_select "form[action='#{archive_admin_client_path(@maria)}'][data-turbo-confirm-title=?]", "Archive Maria Lopez?" # PLT-25
    @maria.update_columns(display_name: "Weeds? Gone LLC") # a "?" in a name doesn't cut the title short
    get admin_client_path(@maria)
    assert_select "form[action='#{archive_admin_client_path(@maria)}'][data-turbo-confirm-title=?]", "Archive Weeds? Gone LLC?"
    @maria.update_columns(display_name: "Maria Lopez")

    patch archive_admin_client_path(@maria)
    assert_equal "Maria Lopez archived. Their history is kept. Their open work (1 open job and 2 sent quotes) stays as it is.", flash[:notice]
    assert as_business(@business) { @maria.reload.archived? }
  end

  test "archiving a service on an open job warns first" do
    open_job = job
    as_business(@business) do
      open_job.line_items.create!(business: @business, name: "Gutter cleaning", catalog_item: @gutters, quantity: 1, unit_price_cents: 100_00, position: 0)
    end
    get admin_catalog_items_path
    assert_select "form[action='#{archive_admin_catalog_item_path(@gutters)}'][data-turbo-confirm=?]",
                  "Gutter cleaning is on 1 open job. Archive it anyway? That job keeps it, but it's hidden from pickers."
    patch archive_admin_catalog_item_path(@gutters)
    assert_match "The open job using it keeps it.", flash[:notice]

    as_business(@business) { open_job.update_columns(status: "completed") }
    assert_equal({}, as_business(@business) { CatalogItem.open_job_counts([ @gutters ]) })
  end

  test "a job moved to another location says its quote keeps the old one; a draft quote can follow" do
    @business.update!(plan_overrides: { "features" => { "locations" => true } })
    main, north = as_business(@business) { [ @business.primary_location, Location.create!(name: "North yard") ] }
    sent = quote
    moved = job(quote: sent, location: north)
    get admin_job_path(moved)
    assert_select "#job-quote-location", /This job is at North yard, but its quote #{sent.number} is at #{main.name}.*Sent quotes keep their location/m
    assert_select "#job-quote-location button", 0

    draft = quote(status: "draft")
    other = job(quote: draft, location: north)
    get admin_job_path(other)
    assert_select "#job-quote-location button", "Move the quote too"
    patch admin_job_quote_location_path(other)
    assert_redirected_to admin_job_path(other)
    assert_equal north, as_business(@business) { draft.reload.location }
    follow_redirect!
    assert_select "#job-quote-location", 0

    third = job(quote: quote(status: "draft"), location: north)
    as_business(@business) { north.update_columns(archived_at: Time.current) }
    get admin_job_path(third)
    assert_select "#job-quote-location", /North yard is archived/
    assert_select "#job-quote-location button", 0
    patch admin_job_quote_location_path(third)
    assert_match "North yard is archived", flash[:alert]
    as_business(@business) { north.update_columns(archived_at: nil) }

    patch admin_job_quote_location_path(moved)
    assert_match "was sent, so it keeps its location", flash[:alert]
    assert_equal main, as_business(@business) { sent.reload.location }

    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { patch admin_job_quote_location_path(moved) }
    sign_in users(:two)
    post switch_admin_business_path, params: { business: businesses(:two).uid }
    assert_not_found_across_businesses { patch admin_job_quote_location_path(moved) }
  end

  test "after an erase, unpaid invoices are flagged on Home and the client until voided" do
    today = @business.today
    unpaid = as_business(@business) { Invoice.start(client: @maria).tap { _1.update_columns(status: "sent", sent_at: 1.day.ago, issued_on: today, due_on: today + 10, total_cents: 50_00) } }
    get admin_root_path
    assert_select "#group-erased_unpaid", 0

    post admin_client_erasure_path(@maria), params: { confirmation: "Maria Lopez" }
    assert_match "1 invoice is still unpaid: void or settle it below.", flash[:notice]
    assert_equal "sent", as_business(@business) { unpaid.reload.status }, "not voided for them"

    get admin_client_path(@maria)
    assert_select "#erased-unpaid", /1 unpaid invoice to settle/
    assert_select "#erased-unpaid a[href='#{new_admin_invoice_payment_path(unpaid)}']", "Record a payment"
    get admin_root_path
    assert_select "#group-erased_unpaid li", /#{unpaid.number}/
    assert_select "#group-erased_unpaid form[action='#{void_admin_invoice_path(unpaid)}']"

    patch void_admin_invoice_path(unpaid), params: { reason: "Client's details erased" }
    assert_equal "void", as_business(@business) { unpaid.reload.status }
    get admin_root_path
    assert_select "#group-erased_unpaid", 0
    get admin_client_path(@maria)
    assert_select "#erased-unpaid", 0
  end
end
