require "test_helper"

# #584: closures, hours and time zones list the booked visits they touch before saving; the
# Hours page lists visits booked when closed, each with "Ask to reschedule".
class Admin::BookedVisitsReviewTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @business = businesses(:one)
    @business.update!(timezone: "America/New_York", weekly_hours: WeeklyHours::WEEKDAYS_8_TO_5)
    @owner = users(:one)
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    @monday = @business.today.next_occurring(:monday) + 7
    as_business(@business) do
      @client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "email", value: "maria@example.com" } ])
      @job = Job.create!(client: @client, title: "Gutters")
    end
  end

  def visit(on = @monday, job: @job, **attrs)
    as_business(@business) do
      job.visits.new({ scheduled_on: on, timing: "exact", start_time: "09:00", duration_minutes: 60 }.merge(attrs)).schedule!(by: @owner, notify_client: false)
    end
  end

  def closure_params = { closure: { reason: "Holiday", starts_on: @monday.iso8601 } }

  test "a closure over booked visits lists them first, and saves once confirmed" do
    booked = visit
    as_business(@business) { booked.update_columns(client_told: booked.client_state.merge("emailed_at" => Time.current.iso8601)) }
    post admin_closures_path, params: closure_params
    assert_response :unprocessable_content
    assert_equal 0, as_business(@business) { Closure.count }
    assert_select "#booked-visits-review", /This closure covers: 1 booked visit/
    assert_select "#booked-visits-review li", /Maria Lopez.*the client was emailed that it's booked/m # E-MAIL-33
    assert_select "input[type=submit][value='Add closure anyway']"
    digest = css_select("input[name=confirm_visits]").first["value"]

    post admin_closures_path, params: closure_params.merge(confirm_visits: digest)
    assert_redirected_to admin_hours_path
    assert_match "1 booked visit is then", flash[:notice]
    assert_equal "scheduled", as_business(@business) { booked.reload.status }, "nothing changes on its own"
  end

  test "a closure over no visits saves straight away" do
    visit(@monday + 1)
    post admin_closures_path, params: closure_params
    assert_redirected_to admin_hours_path
    assert_equal "Closure added: Holiday.", flash[:notice]
  end

  test "editing a closure lists only the visits it newly covers" do
    visit
    closure = as_business(@business) { Closure.create!(reason: "Holiday", starts_on: @monday) }
    patch admin_closure_path(closure), params: { closure: { reason: "Public holiday" } }
    assert_redirected_to admin_hours_path, "the visit it already covered isn't asked about again"
  end

  test "editing a closure onto a visit lists it too" do
    visit(@monday + 1)
    closure = as_business(@business) { Closure.create!(reason: "Holiday", starts_on: @monday) }
    patch admin_closure_path(closure), params: { closure: { ends_on: (@monday + 1).iso8601 } }
    assert_response :unprocessable_content
    assert_select "#booked-visits-review", /1 booked visit/
    assert_equal @monday, as_business(@business) { closure.reload.ends_on }
  end

  test "hours that close a booked weekday list it first" do
    visit
    hours = WeeklyHours::WEEKDAYS_8_TO_5.except("1").transform_values { _1.merge("open" => "1") }
    patch admin_hours_path, params: { hours: }
    assert_response :unprocessable_content
    assert_select "#booked-visits-review", /These hours leave outside them: 1 booked visit/
    assert_equal WeeklyHours::WEEKDAYS_8_TO_5, @business.reload.weekly_hours
    assert_select "input[name='hours[1][open]']:not([checked])", 1, "what they chose is kept"

    patch admin_hours_path, params: { hours:, confirm_visits: css_select("input[name=confirm_visits]").first["value"] }
    assert_redirected_to admin_hours_path
    assert_nil @business.reload.weekly_hours["1"]
    follow_redirect!
    assert_select "#booked-when-closed", /Maria Lopez.*You're closed on Mondays/m
  end

  test "hours closed every day ask first" do
    patch admin_hours_path, params: { hours: { "1" => { opens: "08:00", closes: "17:00" } } }
    assert_response :unprocessable_content
    assert_select "#all-closed-confirm", /Are you sure\? With every day closed, clients can't book you/
    assert_equal WeeklyHours::WEEKDAYS_8_TO_5, @business.reload.weekly_hours

    patch admin_hours_path, params: { hours: { "1" => { opens: "08:00", closes: "17:00" } }, confirm_closed: "1" }
    assert_redirected_to admin_hours_path
    assert_equal({}, @business.reload.weekly_hours)
  end

  test "the hours page lists visits booked when closed; asking to reschedule emails the client once per press" do
    booked = visit
    as_business(@business) { Closure.create!(reason: "Christmas", starts_on: @monday) }
    get admin_hours_path
    assert_select "#booked-when-closed li", /Maria Lopez.*You're closed for Christmas/m
    assert_select "#booked-when-closed button", /Ask to reschedule/

    assert_enqueued_emails 1 do
      post admin_job_visit_reschedule_request_path(@job, booked)
    end
    assert_match "Email on its way: Maria Lopez is asked to pick a new time", flash[:notice]
    message = as_business(@business) { EmailMessage.last }
    assert_equal [ "visit_reschedule", "maria@example.com" ], [ message.kind, message.to ]
    assert_equal %w[scheduled reschedule_asked], as_business(@business) { booked.events.reload.map(&:kind) }
    assert_equal "scheduled", as_business(@business) { booked.reload.status }
    get admin_hours_path
    assert_select "#booked-when-closed", /Asked to reschedule/
  end

  test "asking twice in a row sends one email; past, open-time and unconfirmed asks are refused" do
    booked = visit
    as_business(@business) { Closure.create!(reason: "Christmas", starts_on: @monday) }
    assert_enqueued_emails 1 do
      post admin_job_visit_reschedule_request_path(@job, booked)
      post admin_job_visit_reschedule_request_path(@job, booked)
    end
    assert_equal "Maria Lopez was just asked.", flash[:alert]

    open_time = visit(@monday + 1)
    post admin_job_visit_reschedule_request_path(@job, open_time)
    assert_equal "You're open then, so there's nothing to reschedule.", flash[:alert]

    past = visit(@monday + 1)
    as_business(@business) { past.update_columns(scheduled_on: @business.today - 1) }
    post admin_job_visit_reschedule_request_path(@job, past)
    assert_equal "That visit isn't booked any more.", flash[:alert]

    unconfirmed = users(:unconfirmed)
    BusinessUser.create!(user: unconfirmed, business: @business, role: "admin", active: true)
    sign_in unconfirmed
    post switch_admin_business_path, params: { business: @business.uid }
    travel 2.minutes do
      assert_no_enqueued_emails { post admin_job_visit_reschedule_request_path(@job, booked) }
    end
    assert_match "Confirm your email address", flash[:alert]
  end

  test "the hourly client email limit applies" do
    booked = visit
    as_business(@business) { Closure.create!(reason: "Christmas", starts_on: @monday) }
    as_business(@business) { EmailMessage::CLIENT_EMAILS_PER_HOUR.times { EmailMessage.create!(kind: "quote_sent", to: "x#{_1}@example.com") } }
    assert_no_enqueued_emails { post admin_job_visit_reschedule_request_path(@job, booked) }
    assert_match "a lot of emails to clients in an hour", flash[:alert]
    assert_equal %w[scheduled], as_business(@business) { booked.events.reload.map(&:kind) }
  end

  test "a visit moved before the email goes isn't asked about" do
    booked = visit
    as_business(@business) { Closure.create!(reason: "Christmas", starts_on: @monday) }
    post admin_job_visit_reschedule_request_path(@job, booked)
    as_business(@business) { Visit.find(booked.id).reschedule!({ scheduled_on: @monday + 1 }, by: @owner, notify_client: false) }
    assert_no_emails { perform_enqueued_jobs }
    assert_equal "failed", as_business(@business) { EmailMessage.find_by(kind: "visit_reschedule").status }
  end

  test "the reschedule email says why and how to pick a new time" do
    booked = visit
    as_business(@business) { Closure.create!(reason: "Christmas", starts_on: @monday) }
    perform_enqueued_jobs { post admin_job_visit_reschedule_request_path(@job, booked) }
    mail = ActionMailer::Base.deliveries.last
    assert_match "Please pick a new time for your visit on #{@monday.strftime("%b %-d")}", mail.subject
    assert_match "We need to find a new time for your visit: we're closed for Christmas.", mail.text_part.body.to_s
    assert_match "Needs a new time", mail.html_part.body.to_s
  end

  test "asking to reschedule: the schedule permission, a client email, a booked visit, this business" do
    booked = visit
    sign_out :user
    assert_permission_matrix(owner: true, admin: true, technician: false) { post admin_job_visit_reschedule_request_path(@job, booked) }
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }

    as_business(@business) { @client.contact_methods.first.update!(kind: "phone", value: "5550100100") }
    post admin_job_visit_reschedule_request_path(@job, booked)
    assert_match "has no email address", flash[:alert]

    theirs = as_business(businesses(:two)) do
      job = Job.create!(client: Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ]), title: "Other")
      job.visits.new(scheduled_on: @monday, timing: "anytime").schedule!(by: users(:two), notify_client: false)
    end
    assert_not_found_across_businesses { post admin_job_visit_reschedule_request_path(theirs.job, theirs) }
  end

  test "a new time zone lists the visits on its clock first; they keep their clock times" do
    booked = visit
    patch admin_business_path, params: { business: { timezone: "America/Chicago" } }
    assert_response :unprocessable_content
    assert_select "#booked-visits-review", /The new time zone moves: 1 visit/
    assert_select "#booked-visits-review", /9 am stays 9 am/
    assert_select "input[type=submit][value=?]", "Save business details anyway" # PLT-25
    # Now in the old zone, and after: the same clock time in the new one, which is 10 am now.
    # From late December, a date in the next year shows its year ("Mon, Jan 4, 2027").
    assert_select "#booked-visit-#{booked.uid}", /#{@monday.strftime("%a, %b %-d")}(, #{@monday.year})? · 9 am.*After saving: 9 am Central Time \(US & Canada\) \(10 am Eastern Time \(US & Canada\)\)/m
    assert_equal "America/New_York", @business.reload.timezone

    patch admin_business_path, params: { business: { timezone: "America/Chicago" }, confirm_visits: css_select("input[name=confirm_visits]").first["value"] }
    assert_redirected_to edit_admin_business_path
    assert_equal "America/Chicago", @business.reload.timezone
    assert_equal "09:00", as_business(@business) { Visit.find(booked.id).start_time }
  end

  test "a location's new time zone lists its visits first" do
    @business.update!(plan_overrides: { "features" => { "locations" => true } })
    north = as_business(@business) { Location.create!(name: "North") }
    visit(job: as_business(@business) { Job.create!(client: @client, title: "North job", location: north) })
    patch admin_location_path(north), params: { location: { timezone: "America/New_York" } }
    assert_redirected_to admin_locations_path, "the same zone as the business: nothing moves"
    patch admin_location_path(north), params: { location: { timezone: "America/Denver" } }
    assert_response :unprocessable_content
    assert_select "#booked-visits-review", /1 visit/
    assert_select "#booked-visits-review", /After saving: 9 am Mountain Time \(US & Canada\) \(11 am Eastern Time \(US & Canada\)\)/
    assert_equal "America/New_York", as_business(@business) { north.reload.timezone }
  end
end
