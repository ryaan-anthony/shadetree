require "test_helper"

# CAT-07: lists, the calendar and the dashboard filtered by location, remembered per member.
class Admin::LocationFiltersTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(plan_overrides: { "features" => { "locations" => true } })
    @main = @business.primary_location
    as_business(@business) do
      @north = Location.create!(name: "North yard", timezone: "America/Chicago", weekly_hours: { "1" => { "opens" => "10:00", "closes" => "12:00" } })
      @maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ], properties_attributes: [ { address_line1: "1 Elm St", billing: true } ])
      @here = Quote.start(client: @maria, location: @main).tap { _1.update!(title: "Main quote") }
      @there = Quote.start(client: @maria, location: @north).tap { _1.update!(title: "North quote") }
      Job.create!(client: @maria, property: @maria.properties.first, title: "Main job", location: @main)
      Job.create!(client: @maria, property: @maria.properties.first, title: "North job", location: @north)
      ServiceRequest.create!(client: @maria, source: "phone", description: "North request", location: @north)
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def member = business_users(:one).reload

  def choose_location(choice, return_to: admin_quotes_path)
    patch admin_location_filter_path, params: { location: choice, return_to: }
    assert_redirected_to return_to
    follow_redirect!
  end

  test "lists show every location until one is chosen, and the choice is remembered" do
    get admin_quotes_path
    assert_select "select#location-filter option[selected]", "All locations"
    assert_select "body", /Main quote.*North quote|North quote.*Main quote/m

    assert_select "form[action='#{admin_location_filter_path}'] input[name=_method][value=patch]"
    choose_location(@north.uid)
    assert_equal @north.uid, member.location_filter
    assert_select "select#location-filter option[selected]", "North yard"
    assert_select "body", text: /Main quote/, count: 0
    assert_match "North quote", response.body

    post search_admin_quotes_path, params: { q: "" }
    assert_no_match "Main quote", response.body, "searches keep the filter"
    get admin_jobs_path
    assert_match "North job", response.body
    assert_no_match "Main job", response.body
    get admin_service_requests_path(status: "new")
    assert_match "North request", response.body

    choose_location("all", return_to: admin_jobs_path(filter: "active"))
    assert_match "Main job", response.body
    assert_equal "all", member.location_filter
  end

  test "a GET with ?location= shows that location once and saves nothing (#590)" do
    get admin_quotes_path(location: @north.uid)
    assert_nil member.location_filter, "a shared link doesn't change the saved filter"
    assert_select "select#location-filter option[selected]", "North yard"
    assert_no_match "Main quote", response.body

    get admin_quotes_path
    assert_match "Main quote", response.body, "the next page is back to the saved filter"

    choose_location(@north.uid)
    get admin_jobs_path(location: "all")
    assert_match "Main job", response.body
    assert_equal @north.uid, member.location_filter, "a colleague's link with location=all leaves it alone"
  end

  test "the filter only returns to staff pages, and ignores unknown locations (#590)" do
    patch admin_location_filter_path, params: { location: @north.uid, return_to: "https://evil.example/admin" }
    assert_redirected_to admin_root_path
    patch admin_location_filter_path, params: { location: "all", return_to: "//evil.example/admin" }
    assert_redirected_to admin_root_path
    assert_equal "all", member.location_filter
    patch admin_location_filter_path, params: { location: businesses(:two).primary_location.uid, return_to: admin_jobs_path }
    assert_equal "all", member.location_filter
  end

  test "support viewing as a member switches what they see, not the member's saved filter (#590)" do
    sign_out users(:one)
    sign_in_operator(users(:two))
    post ops_business_impersonation_path(@business), params: { member: business_users(:one).uid, reason: "Ticket: filter" }
    assert_equal "You're viewing the app as #{users(:one).full_name}, read-only.", flash[:notice]
    patch admin_location_filter_path, params: { location: @north.uid, return_to: admin_quotes_path(filter: "drafts") }
    assert_redirected_to admin_quotes_path(filter: "drafts", location: @north.uid)
    assert_nil member.location_filter
  end

  test "a member's default location is their starting filter" do
    business_users(:one).update!(default_location: @north)
    get admin_jobs_path
    assert_no_match "Main job", response.body
  end

  test "the starting filter is the one location a member works at, like new documents" do
    as_business(@business) { LocationMember.create!(location: @north, user: users(:one)) }
    get admin_jobs_path
    assert_no_match "Main job", response.body
  end

  test "the calendar names each visit's location when showing all, and a location's team when filtered" do
    tech = member_with_role(:technician)
    as_business(@business) do
      LocationMember.create!(location: @north, user: tech)
      Job.find_by!(title: "North job").visits.new(scheduled_on: Date.new(2026, 11, 23), timing: "anytime").schedule!(by: users(:one), notify_client: false)
    end
    get admin_schedule_path(view: "week", date: "2026-11-23", location: "all")
    assert_match "· North yard", response.body
    assert_select "#schedule-members", /#{users(:one).full_name}/
    get admin_schedule_path(view: "week", date: "2026-11-23", location: @north.uid)
    assert_select "#schedule-members", text: /#{users(:one).full_name}/, count: 0
    assert_select "#schedule-members", /#{tech.full_name}/
    assert_no_match "· North yard", response.body
  end

  test "the calendar and dashboard follow the filter, with the location's hours and time zone" do
    choose_location(@north.uid, return_to: admin_root_path)
    assert_select ".page-lede", /North yard stands/
    get admin_schedule_path(view: "day", date: "2026-11-23")
    assert_select "select#location-filter option[selected]", "North yard"
    monday = Date.new(2026, 11, 23)
    north = as_business(@business) { ScheduleView.new(@business, view: "day", date: monday, location: @north).then { [ _1.hours, _1.shades_on(monday).size ] } }
    assert_equal [ 10...12, 0 ], north, "North yard's Monday, 10 to noon, fills the grid"
    main = as_business(@business) { ScheduleView.new(@business, view: "day", date: monday).hours }
    assert_equal ScheduleView::DEFAULT_HOURS.first...ScheduleView::DEFAULT_HOURS.last, main, "the main location has no hours set"
  end

  test "no filter with one location, and another business's location is ignored" do
    theirs = businesses(:two).primary_location
    get admin_quotes_path(location: theirs.uid)
    assert_nil member.location_filter
    assert_match "Main quote", response.body

    as_business(@business) { [ @there, Job.find_by!(title: "North job"), ServiceRequest.last ].each(&:destroy!); @north.destroy! }
    get admin_quotes_path
    assert_select "select#location-filter", 0
  end
end
