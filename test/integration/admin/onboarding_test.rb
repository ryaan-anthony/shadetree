require "test_helper"

# ACC-05: the setup checklist, returning to it, the sample quote, the metric and the welcome.
# #289: required steps (services, a client, the first quote; #618: then approved, scheduled and
# paid) on Home; #482, #498, #502: optional ones below them (getting paid online, the request form, hours) that never hold it open.
class Admin::OnboardingTest < ActionDispatch::IntegrationTest
  setup do
    use_fake_payment_gateway # online payments can be set up, so the payments step shows
    IndustryPreset.sync!
    @business = businesses(:one)
    @business.update!(industry: "landscaping", phone: nil, onboarded_at: nil)
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def step(key) = css_select("#setup-#{key}").first

  test "a new business sees the checklist, ticking from real data" do
    post admin_business_path, params: { business: { name: "Fresh Start Lawns", industry: "landscaping" } }
    assert_redirected_to edit_admin_workflow_path(from: "setup") # #621: how they work, first
    get admin_root_path
    assert_select "h2", /Set up your business/
    assert_select ".card", /0 of 6 done/
    assert_select "#setup-checklist[data-tour=checklist] progress[max='6'][value='0']" # ACC-08's tour points here
    assert_equal %w[setup-services setup-client setup-quote setup-approved setup-schedule setup-payment setup-payments setup-requests setup-hours],
                 css_select("#setup-checklist li[id^=setup-]").map { _1["id"] }
    assert_select "#setup-optional", "Optional, when you're ready"
    assert_select "ul[aria-labelledby=setup-optional] > li", 3
    assert_select "#setup-services form[action=?] button", admin_catalog_presets_path, /Add \d+ starter services/
    assert_select "#setup-payments a[href=?]", admin_payment_account_path, "Set up payments"
  end

  # PLT-30 (owner audit, 2026-12-19): the request form's settings preview the top of the page,
  # following the intro as it's typed, with a link to the page itself.
  test "Settings → Request form previews the page beside the fields" do
    @business.update!(request_form_intro: "We reply within a day.")
    get edit_admin_business_path(tab: "request_form")
    assert_select ".form-split-lg[data-controller=live-text] > aside.sticky-aside #request-form-preview", /Request a quote.*We reply within a day\./m
    assert_select "#business_request_form_intro[data-live-text-target=source]"
    assert_select "#request-form-preview [data-live-text-target=preview][data-default=?]", "Tell us what you need and #{@business.name} will get back to you."
    assert_select "#request-preview-open[target=_blank][href=?]", public_request_url(@business.handle)
  end

  # ACC-12 (owner, 2026-12-19): progress and the next step, with the card's green button; "All
  # steps" holds the rest (and the card's foot); the tour offer's button is Secondary.
  test "the checklist leads with the next step; All steps opens the rest" do
    post admin_business_path, params: { business: { name: "Fresh Start Lawns", industry: "landscaping" } }
    get admin_root_path
    assert_select "#setup-progress-text", "0 of 6 done"
    assert_select "#setup-next[data-setup-next=setup-services]", /Next step.*Add your services and prices/m
    assert_select "#setup-next form[action=?] button.btn-primary", admin_catalog_presets_path, /Add \d+ starter services/
    assert_select "#setup-checklist details#setup-all-steps:not([open]) summary", /All steps\s*6 to get started, 3 optional/
    assert_select "#setup-all-steps li.setup-step-next#setup-services .badge", "Next"
    assert_select "#setup-all-steps #setup-services form button.btn-secondary"
    assert_select "#setup-all-steps li.setup-step-next", 1
    assert_select "#tour-offer [data-tour-start].btn-secondary"
    assert_select ".page-head .btn-primary", 0, "Home still has no page Primary"

    as_business(Business.find_by!(name: "Fresh Start Lawns")) { CatalogItem.create!(name: "Mowing", unit_price: "40") }
    get admin_root_path
    assert_select "#setup-next[data-setup-next=setup-client] a.btn-primary[href=?]", new_admin_client_path(from: "setup"), "Add a client"
    assert_select "#setup-all-steps #setup-services .sr-only", "Done:"
  end

  test "each step opens the real feature and comes back" do
    @business.update!(email: nil)
    get admin_root_path
    # A phone or email comes first, inside the quote step.
    assert_select "#setup-quote a[href=?]", edit_admin_business_path(from: "setup", anchor: "contact-details"), "Add your phone or email"
    get edit_admin_business_path(from: "setup")
    assert_select "input[name=from][value=setup]"
    patch admin_business_path, params: { from: "setup", business: { phone: "555-0100" } }
    assert_redirected_to admin_root_path

    # Starter services in one action, back to the checklist.
    names = IndustryPreset.for("landscaping").item_list.map(&:name)
    post admin_catalog_presets_path, params: { industry: "landscaping", from: "setup", names: }
    assert_redirected_to admin_catalog_prices_path(from: "setup") # #483: priced on one page, then Home
    assert_equal names.size, as_business(@business) { CatalogItem.count }

    post admin_clients_path, params: { from: "setup", client: { display_name: "Maria Lopez", contact_methods_attributes: { "0" => { kind: "phone", value: "5550100100" } } } }
    assert_redirected_to admin_root_path
    get admin_root_path
    assert_select "#setup-client .sr-only", "Done:"
    assert_select "#setup-quote a[href=?]", new_admin_quote_path(from: "setup")
  end

  test "the first quote, approved, scheduled and paid completes it, without online payments; the time to first quote is recorded" do
    quote = nil
    travel_to(@business.created_at + 2.hours) do
      as_business(@business) do
        @business.update!(phone: "555-0100")
        client = Client.create!(display_name: "Maria", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
        CatalogItem.create!(name: "Mowing", unit_price: "40")
        quote = Quote.start(client:)
        quote.sync_line_items([ { "key" => "a", "name" => "Mowing", "quantity" => "1", "unit_price" => "40" } ])
        quote.save!
        quote.mark_sent!(by: users(:one), channel: "link")
      end
    end
    assert_in_delta 2.hours.to_i, @business.reload.seconds_to_first_quote, 1
    get admin_root_path
    assert_select ".card", /3 of 6 done/, "#618: the checklist carries on past the first send"
    assert_select "#setup-quote .sr-only", "Done:"
    assert_select "#setup-approved a[href=?]", admin_quote_path(quote, from: "setup"), "Open the quote"

    as_business(@business) do
      quote.record_response!(:approve, by: users(:one), signer_name: "Maria", message: "Phone")
      job = quote.jobs.reload.first || Job.create!(client: quote.client, title: "Mowing")
      job.visits.new(scheduled_on: @business.today + 1, timing: "anytime", duration_minutes: 60).schedule!(by: users(:one))
      invoice = Invoice.start(client: quote.client)
      invoice.sync_line_items([ { "key" => "a", "name" => "Mowing", "quantity" => "1", "unit_price" => "40" } ])
      invoice.save!
      invoice.record_payment!(by: users(:one), amount: "40", payment_method: "cash", received_on: @business.today)
    end
    get admin_root_path
    assert_select "h2", { text: /Set up your business/, count: 0 }, "getting paid online, requests and hours are optional (#482)"
    # The optional steps stay, on their own, until they're done too.
    assert_select "#setup-checklist h2", "You're set up"
    assert_select "#setup-checklist", /A few more things, when you're ready/
    assert_select "#setup-quote", 0
    assert_select "#setup-requests"
    assert_nil @business.reload.onboarded_at
    as_business(@business) { PaymentAccount.create!(account_id: "acct_test1", details_submitted: true, charges_enabled: true, payouts_enabled: true) }
    @business.update!(request_form_enabled: true, weekly_hours: WeeklyHours::WEEKDAYS_8_TO_5)
    get admin_root_path
    assert_select "#setup-checklist", 0
    # Finished is remembered: clearing a detail later doesn't bring it back.
    assert @business.reload.onboarded_at
    @business.update!(phone: nil, weekly_hours: nil)
    get admin_root_path
    assert_select "h2", { text: /Set up your business/, count: 0 }
  end

  test "starter services come without prices, so the step asks for them next" do
    as_business(@business) { CatalogItem.create!(name: "Mowing") }
    get admin_root_path
    assert_select "#setup-services a[href=?]", admin_catalog_prices_path(from: "setup"), "Set your prices" # #483: one page for them all
    assert_select "#setup-services", /Give at least one service a price/ # #483: why it's still open

    # The prices page keeps from=setup, so saving comes back Home.
    get admin_catalog_prices_path(from: "setup")
    assert_select "#set-prices input[name=from][value=setup]"
    patch admin_catalog_prices_path, params: { from: "setup", prices: { as_business(@business) { CatalogItem.first.uid } => "40" } }
    assert_redirected_to admin_root_path
    get admin_root_path
    assert_select "#setup-services .sr-only", "Done:"
  end

  test "with only $0 prices the step stays open and opens the Services list, not an empty prices page" do
    as_business(@business) { CatalogItem.create!(name: "Mowing", unit_price: "0") }
    get admin_root_path
    assert_select "#setup-services a[href=?]", admin_catalog_items_path, "Set your prices"
    assert_select "#setup-services a[href=?]", admin_catalog_prices_path(from: "setup"), count: 0
    assert_select "#setup-services", /A price of \$0 doesn't count. Give at least one service a price above \$0./

    # Reached anyway (an old tab), the empty prices page still goes Home.
    get admin_catalog_prices_path(from: "setup")
    assert_select "h2", "Every service has a price"
    assert_select "a[href=?]", admin_root_path, "Back to Home"
  end

  test "each Owner can hide the checklist for themselves, and show it again" do
    patch admin_dismiss_setup_path
    assert_redirected_to admin_root_path
    follow_redirect!
    assert_select "h2", { text: /Set up your business/, count: 0 }
    assert_nil @business.reload.onboarded_at

    owner = member_with_role(:owner)
    sign_in owner
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_root_path
    assert_select "h2", /Set up your business/

    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
    patch admin_show_setup_path
    follow_redirect!
    assert_select "h2", /Set up your business/
  end

  test "/admin/setup, an address people guess, opens the checklist on Home" do
    get "/admin/setup"
    assert_redirected_to "/admin#setup-checklist"
  end

  test "the checklist is the Owner's: an Admin's Home has none, nor its Show button (F2, #655)" do
    sign_in member_with_role(:admin)
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_root_path
    assert_select "#setup-checklist", 0
    assert_select "form[action=?]", admin_show_setup_path, 0
  end

  test "the payments step follows the Stripe account, and is left out when payments can't be set up" do
    account = as_business(@business) { PaymentAccount.create!(account_id: "acct_test1", details_submitted: false) }
    get admin_root_path
    assert_select "#setup-payments a[href=?]", admin_payment_account_path, "Finish setting up"
    account.update_columns(details_submitted: true, requirements_pending: [ "id" ])
    get admin_root_path
    assert_select "#setup-payments", /Stripe is checking your details/
    assert_select "#setup-payments a", "See where it's at"
    account.update_columns(charges_enabled: true, payouts_enabled: true, requirements_pending: [])
    get admin_root_path
    assert_select "#setup-payments .sr-only", "Done:"

    as_business(@business) { PaymentAccount.delete_all }
    use_fake_payment_gateway(configured: false)
    get admin_root_path
    assert_select "#setup-payments", 0, "no Stripe key: the step isn't there"
    assert_select ".card", /0 of 6 done/
  end

  test "#482: a phone or an email is enough for the quote step, and it names what's missing" do
    @business.update!(email: nil, address_line1: nil)
    get admin_root_path
    assert_select "#setup-quote", /Add your phone number or business email first/
    @business.update!(email: "office@example.com")
    get admin_root_path
    assert_select "#setup-quote a[href=?]", new_admin_quote_path(from: "setup"), "Create a quote"
    get edit_admin_business_path
    assert_select "#contact-details", /so clients can reach you/
    %w[business_email business_phone].each { assert_select "label[for=#{_1}] .label-optional", 0, "#{_1} isn't marked optional" }
    assert_select "label[for=business_website] .label-optional"
  end

  test "#498: Take requests online turns the form on in one click, then offers its link" do
    @business.update!(request_form_enabled: false)
    get admin_root_path
    assert_select "#setup-requests form[action=?] button", admin_business_path, "Turn it on"
    patch admin_business_path, params: { tab: "request_form", from: "setup", business: { request_form_enabled: "1" } }
    assert_redirected_to admin_root_path
    assert_equal "Your request form is on.", flash[:notice]
    assert @business.reload.request_form_enabled?
    get admin_root_path
    assert_select "#setup-requests .sr-only", "Done:"
    assert_select "#setup-requests input[data-clipboard-target=source][value=?]", public_request_url(@business.handle)
    assert_select "#setup-requests button[aria-label=?]", "Copy your request form link"
  end

  test "a business that finished setup before the optional steps existed isn't shown them" do
    @business.update!(onboarded_at: 1.month.ago, request_form_enabled: false, weekly_hours: nil)
    get admin_root_path
    assert_select "#setup-checklist", 0
  end

  test "hiding works while only the optional steps are left" do
    @business.update!(first_quote_sent_at: 1.day.ago)
    as_business(@business) do
      CatalogItem.create!(name: "Mowing", unit_price: "40")
      Client.create!(display_name: "Maria", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
    end
    get admin_root_path
    assert_select "#setup-checklist button[aria-label=?]", "Hide the setup checklist"
    patch admin_dismiss_setup_path
    get admin_root_path
    assert_select "#setup-checklist", 0
  end

  test "#502: Set your hours opens the hours page and comes back once they're set" do
    @business.update!(weekly_hours: nil)
    get admin_root_path
    assert_select "#setup-hours a[href=?]", admin_hours_path(from: "setup"), "Set your hours"
    get admin_hours_path(from: "setup")
    assert_select "#weekly-hours input[name=from][value=setup]"
    @business.update!(plan_overrides: { "features" => { "locations" => true } })
    north = as_business(@business) { Location.create!(name: "North yard") }
    get admin_hours_path(from: "setup")
    assert_select "a[href=?]", admin_hours_path(location: north, from: "setup") # switching location keeps it
    patch admin_hours_path, params: { preset: "weekdays", from: "setup" }
    assert_redirected_to admin_root_path
    get admin_root_path
    assert_select "#setup-hours .sr-only", "Done:"
  end

  test "support viewing as the member can't hide or show their checklist" do
    sign_in_operator # users(:one), viewing as business two's owner
    post ops_business_impersonation_path(businesses(:two)), params: { member: business_users(:two).uid, reason: "Ticket: checklist" }
    patch admin_dismiss_setup_path
    assert_nil business_users(:two).reload.setup_hidden_at, "read-only while viewing as them"
    patch admin_show_setup_path
    assert_nil business_users(:two).reload.setup_hidden_at
  end

  test "the sample quote shows the client page with branding and saves nothing" do
    counts = -> { as_business(@business) { [ Quote.count, Client.count, Property.count, ClientLink.count, UsageEvent.count ] } }
    before = counts.call
    get admin_sample_quote_path
    assert_response :success
    assert_select ".banner", /Sample quote/
    assert_select ".quote-doc-title", IndustryPreset.for("landscaping").item_list.first.name
    assert_select ".quote-doc-meta", /Jordan Rivera/
    assert_select ".quote-doc-lines tbody tr", 3
    assert_select "header.client-head", /#{@business.name}/
    assert_equal before, counts.call
  end

  test "only Owners and Admins see the checklist and the sample; technicians get a welcome on My day" do
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { get admin_sample_quote_path }
    assert_permission_matrix(owner: true, admin: true, technician: false) { patch admin_dismiss_setup_path }

    tech = member_with_role(:technician)
    sign_in tech
    post switch_admin_business_path, params: { business: @business.uid }
    get admin_root_path
    assert_redirected_to admin_my_day_path
    follow_redirect!
    assert_select "h2", { text: /Set up your business/, count: 0 }
    assert_select "h2", /Welcome to #{@business.name}/
    patch admin_dismiss_welcome_path
    get admin_my_day_path
    assert_select "h2", { text: /Welcome to/, count: 0 }
  end
end
