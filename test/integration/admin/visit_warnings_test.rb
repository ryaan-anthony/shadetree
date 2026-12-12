require "test_helper"

# JOB-02: the form shows warnings before booking, books several days at once, and the people
# going choose how they hear about it.
class Admin::VisitWarningsTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 11, 23, 15) # the visits below are still to come (#502 warns about past ones)
    @business = businesses(:one)
    @business.update!(timezone: "America/New_York", weekly_hours: WeeklyHours::WEEKDAYS_8_TO_5)
    @tech = member_with_role(:technician)
    as_business(@business) do
      maria = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      @job = Job.create!(client: maria, title: "Spring cleanup")
      Closure.create!(reason: "Thanksgiving", starts_on: Date.new(2026, 11, 26))
    end
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def visit_fields(**fields) = { scheduled_on: "2026-11-24", timing: "exact", start_time: "09:00", duration_hours: "2", assignee_ids: [ "", @tech.id ] }.merge(fields)
  def visits = as_business(@business) { @job.visits.in_order.to_a }

  # What the form sends back with "Schedule anyway": a digest of the warnings it showed.
  def shown_confirm = css_select("input[name=confirm]").first&.[]("value")

  test "a warning comes back to the form first, then Schedule anyway books it" do
    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-11-26") }
    assert_response :unprocessable_content
    assert_select ".banner-warning li", "You're closed for Thanksgiving."
    assert_select "input[type=submit][value='Schedule anyway']"
    confirm = shown_confirm
    assert_empty visits

    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-11-28", start_time: "22:00"), confirm: }
    assert_response :unprocessable_content, "a change after the warnings is checked again"
    assert_select ".banner-warning li", "You're closed on Saturdays."

    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-11-26"), confirm: }
    assert_redirected_to admin_job_path(@job)
    assert_equal [ Date.new(2026, 11, 26) ], visits.map(&:scheduled_on)
  end

  # #502: now is Mon, Nov 23, 10 am in New York.
  test "a past time warns, with Schedule anyway" do
    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-11-23", timing: "window", start_time: "08:00", window_end_time: "09:30") }
    assert_response :unprocessable_content
    assert_select ".banner-warning li", "That time has passed."
    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-11-23", timing: "window", start_time: "08:00", window_end_time: "09:30"), confirm: shown_confirm }
    assert_redirected_to admin_job_path(@job)
    assert_equal 1, visits.size
  end

  test "the form says when hours aren't set, so closed days aren't checked" do
    get new_admin_job_visit_path(@job)
    assert_select "#hours-not-set", count: 0
    @business.update!(weekly_hours: nil)
    get new_admin_job_visit_path(@job)
    assert_select "#hours-not-set", /Your hours aren't set, so closed days can't be checked/
    assert_select "#hours-not-set a[href='#{admin_hours_path}']", "Set hours"
    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-11-23") }
    assert_select "#hours-not-set", 1, "still there with the warnings"

    @business.update!(plan_overrides: { "features" => { "custom_roles" => true }, "limits" => { "team_members" => nil } })
    dispatcher = as_business(@business) { Role.create!(name: "Dispatcher", permissions: %w[schedule]) }
    dee = User.create!(email: "dee@example.com", password: "password123", first_name: "Dee", confirmed_at: Time.current)
    BusinessUser.create!(user: dee, business: @business, role: "custom", role_id: dispatcher.id)
    sign_in dee
    post switch_admin_business_path, params: { business: @business.uid }
    get new_admin_job_visit_path(@job)
    assert_select "#hours-not-set", /closed days can't be checked/
    assert_select "#hours-not-set a", 0, "no link for someone who can't change settings"
    assert_select "#hours-not-set", /Ask an owner or admin to set them\./
  end

  test "for a job at another location, Set hours opens that location's hours" do
    @business.update!(plan_overrides: { "features" => { "locations" => true } })
    branch = as_business(@business) { Location.create!(name: "Austin yard", timezone: "America/Chicago") }
    as_business(@business) { @job.update!(location: branch) }
    get new_admin_job_visit_path(@job)
    assert_select "#hours-not-set", 0, "the branch started with the business's hours"
    as_business(@business) { branch.update!(weekly_hours: nil) }
    get new_admin_job_visit_path(@job)
    assert_select "#hours-not-set a[href=?]", admin_hours_path(location: branch), "Set hours"
  end

  test "no warnings, no extra step" do
    post admin_job_visits_path(@job), params: { visit: visit_fields }
    assert_redirected_to admin_job_path(@job)
  end

  test "several days from the form: a range skipping closed days, plus a day picked on its own" do
    get new_admin_job_visit_path(@job)
    assert_select "details summary", "More than one day"
    assert_select "input[name=through]"
    assert_select "input#skip_closed[checked]"

    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-11-25"), through: "2026-11-30", skip_closed: "1", extra_dates: [ "2026-12-02", "" ] }
    assert_redirected_to admin_job_path(@job)
    assert_equal [ "Wed, Nov 25", "Fri, Nov 27", "Mon, Nov 30", "Wed, Dec 2" ], visits.map { _1.scheduled_on.strftime("%a, %b %-d") }, "Thanksgiving and the weekend skipped"
    assert_equal "4 visits scheduled, Nov 25 to Dec 2.", flash[:notice]
    assert visits.all? { _1.starts_at.in_time_zone(@business.time_zone).hour == 9 }

    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-01-01"), through: "9999-12-31", skip_closed: "0" }
    assert_response :unprocessable_content
    assert_select ".banner-danger", /more than #{Visit::MAX_DAYS} days/
    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-12-10"), through: "2026-12-01" }
    assert_select ".banner-danger", /The last day is before the first/
  end

  test "unticking Skip days you're closed survives the warning step" do
    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-11-25"), through: "2026-11-30", skip_closed: "0" }
    assert_select "input#skip_closed:not([checked])"
    assert_select ".banner-warning li", /Thanksgiving/
    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-11-25"), through: "2026-11-30", skip_closed: "0", confirm: shown_confirm }
    assert_equal 6, visits.size, "the days that were warned about are the days booked"
  end

  test "editing warns only when the time or crew changes" do
    post admin_job_visits_path(@job), params: { visit: visit_fields(start_time: "16:00") }
    post admin_job_visits_path(@job), params: { visit: visit_fields(start_time: "16:00"), confirm: shown_confirm }
    visit = visits.sole
    patch admin_job_visit_path(@job, visit), params: { visit: { instructions: "Bring the ladder", lock_version: visit.lock_version } }
    assert_redirected_to admin_job_path(@job), "already outside hours, but only the instructions changed"
    patch admin_job_visit_path(@job, visit), params: { visit: { start_time: "16:30", lock_version: visit.reload.lock_version } }
    assert_response :unprocessable_content
    assert_select ".banner-warning li", /outside your hours/
    assert_select "input[type=submit][value='Save anyway']"
  end

  test "technicians can't book visits" do
    sign_in @tech
    post switch_admin_business_path, params: { business: @business.uid }
    post admin_job_visits_path(@job), params: { visit: visit_fields, through: "2026-11-27" }
    assert_response :forbidden
  end

  test "technicians choose how they hear about their visits" do
    sign_in @tech
    post switch_admin_business_path, params: { business: @business.uid }
    get settings_admin_notifications_path
    assert_select "input[name='email[]'][value=visit_assigned][checked]"
    assert_select "input[name='email[]'][value=visit_cancelled][checked]"
    assert_select "input[name='email[]'][value=quote_approved]", 0
  end

  # #654 (QA, Summit Air): Marcus had 8–10 and 9–10 site visits from requests and a 9–11 job visit
  # on one Monday, and nothing warned. Each booking path warns about the others.
  test "#654: site visits from requests and a job visit on the same Monday warn about each other" do
    @business.update!(plan_overrides: { "limits" => { "team_members" => nil } }) # Summit's crew fits
    leo = member_with_role(:technician)
    requests = as_business(@business) do
      client = Client.create!(display_name: "Acme Offices", contact_methods_attributes: [ { kind: "email", value: "office@example.com" } ])
      [ ServiceRequest.create!(client:, source: "phone", description: "Rooftop unit"), ServiceRequest.create!(client:, source: "phone", description: "Tune-up") ]
    end
    follow_up = ->(**fields) { { user_id: @tech.id, kind: "visit", scheduled_on: "2026-11-30", timing: "window", start_time: "08:00", window_end_time: "10:00", duration_hours: "" }.merge(fields) }

    # Logged after a call, with a site visit for the tech, 8–10: nothing else that day yet.
    post admin_service_requests_path, params: { service_request: { client: requests.first.client.uid, source: "phone", description: "No heat" }, request_follow_up: follow_up.() }
    assert_response :redirect

    # Logged with a 9–10 site visit: overlaps the first.
    post admin_service_requests_path, params: { service_request: { client: requests.first.client.uid, source: "phone", description: "Noisy fan" },
                                                request_follow_up: follow_up.(start_time: "09:00") }
    assert_response :unprocessable_content
    assert_select ".banner-warning li", "#{@tech.full_name} has a site visit for Acme Offices then (8–10 am)."
    post admin_service_requests_path, params: { service_request: { client: requests.first.client.uid, source: "phone", description: "Noisy fan" },
                                                request_follow_up: follow_up.(start_time: "09:00"), confirm: shown_confirm }
    assert_response :redirect

    # Assigned from the request page, 9–10: overlaps both.
    patch admin_service_request_follow_up_path(requests.first), params: { request_follow_up: follow_up.(start_time: "09:00") }
    assert_response :unprocessable_content
    assert_select ".banner-warning li", 2

    # A job visit for two, 9–11: overlaps both site visits for the tech, not for Leo.
    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-11-30", timing: "window", start_time: "09:00", window_end_time: "11:00", assignee_ids: [ "", @tech.id, leo.id ]) }
    assert_response :unprocessable_content
    assert_select ".banner-warning li", 2
    assert_select ".banner-warning li", /\A#{@tech.full_name} has a site visit for Acme Offices then/

    # Assigned from the request page after the job visit is booked: warns about all three.
    post admin_job_visits_path(@job), params: { visit: visit_fields(scheduled_on: "2026-11-30", timing: "window", start_time: "09:00", window_end_time: "11:00", assignee_ids: [ "", @tech.id, leo.id ]),
                                                confirm: shown_confirm }
    assert_redirected_to admin_job_path(@job)
    patch admin_service_request_follow_up_path(requests.last), params: { request_follow_up: follow_up.(user_id: leo.id, start_time: "10:00", window_end_time: "11:00") }
    assert_response :unprocessable_content
    assert_select ".banner-warning li", "#{leo.full_name} is on #{@job.number} Spring cleanup then (9–11 am)."
    post admin_service_requests_path, params: { service_request: { client: requests.first.client.uid, source: "phone", description: "Thermostat" },
                                                request_follow_up: follow_up.(user_id: leo.id, start_time: "10:00", window_end_time: "11:00") }
    assert_response :unprocessable_content, "and when logging a request"
    assert_select ".banner-warning li", "#{leo.full_name} is on #{@job.number} Spring cleanup then (9–11 am)."
  end
end
