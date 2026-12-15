require "test_helper"

# JOB-13 (#650): with Quotes off, New job's Repeat card, a request's job repeated from its page,
# the first job's Visits card (skip, stop), roles and tenancy.
class Admin::JobRepeatTest < ActionDispatch::IntegrationTest
  setup do
    @business = businesses(:one)
    @business.update!(quotes_enabled: false)
    @owner = users(:one)
    travel_to Time.utc(2027, 1, 4, 15)
    @client = as_business(@business) do
      Client.create!(display_name: "Dale's client", contact_methods_attributes: [ { kind: "email", value: "client@example.com" } ],
                     properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
    end
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def series_params(**overrides)
    { frequency: "weekly", interval_months: "3", starts_on: "2027-01-07", ends: "count", occurrences_count: "4", ends_on: "",
      timing: "window", start_time: "08:00", window_end_time: "10:00", duration_hours: "1", crew_ids: [ "", @owner.id.to_s ] }.merge(overrides)
  end

  def job_params(repeat: "1", series: series_params)
    { client: @client.uid, property: as_business(@business) { @client.properties.first.uid }, title: "Weekly mowing", repeat:, series:,
      line_items_attributes: { "0" => { name: "Mowing", quantity: "1", unit_price: "85", taxable: "0" } } }
  end

  def last_job = as_business(@business) { Job.where(series_id: nil).or(Job.where(occurrence: 1)).order(:id).last }

  test "New job's Repeat card books the visits, the job first, and the client gets one Your schedule email" do
    get new_admin_job_path
    assert_select "#job-repeat-card input#job-repeat[type=checkbox]"
    assert_select "#job-repeat-card input#repeat_crew_#{@owner.id}[checked]", 1, "#649: the only member is ticked"

    post admin_jobs_path, params: { job: job_params }
    job = last_job
    assert_redirected_to admin_job_path(job)
    assert_equal "Job #{job.number} created. Its visits are booked.", flash[:notice]
    series = as_business(@business) { job.anchored_series }
    assert_equal [ "Weekly mowing (1 of 4)", 4 ], [ job.title, as_business(@business) { series.jobs.count } ]
    assert_equal [ "visit_schedule" ], as_business(@business) { EmailMessage.pluck(:kind) }

    follow_redirect!
    assert_select "#series li[id^=series-visit-]", 4
    assert_select "#series", /Weekly from Jan 7, 4 times; \$85\.00 each/
    assert_select "#quote-series-figures", 0
    assert_select "#series-schedule-email", /“Your schedule” was emailed to Dale's client on Jan 4, 2027\./
    other = as_business(@business) { series.jobs.second }
    get admin_job_path(other)
    assert_select "a[href=?]", admin_job_path(job, anchor: "series"), text: job.number
  end

  test "an incomplete schedule shows why and saves nothing; unticked, it's a plain job" do
    assert_no_difference -> { as_business(@business) { Job.count } } do
      post admin_jobs_path, params: { job: job_params(series: series_params(starts_on: "")) }
    end
    assert_response :unprocessable_content
    assert_select ".banner-danger", /Choose the date of the first visit/
    assert_select "input#job-repeat[checked]"

    post admin_jobs_path, params: { job: job_params(repeat: "0") }
    job = last_job
    assert_equal [ "Weekly mowing", nil ], [ job.title, as_business(@business) { job.anchored_series } ]
  end

  test "a job with nothing booked, like one from a request, repeats from its page; with Quotes on there's no card" do
    post admin_jobs_path, params: { job: job_params(repeat: "0") }
    job = last_job
    get admin_job_path(job)
    assert_select "a#job-repeat[href=?]", edit_admin_job_path(job, anchor: "job-repeat-card")
    get edit_admin_job_path(job)
    assert_select "#job-repeat-card"

    patch admin_job_path(job), params: { job: { lock_version: job.lock_version, title: "Weekly mowing", repeat: "1", series: series_params } }
    assert_redirected_to admin_job_path(job)
    assert_equal "Weekly mowing (1 of 4)", job.reload.title
    get admin_job_path(job)
    assert_select "a#job-repeat", 0, "already repeating"

    @business.update!(quotes_enabled: true)
    get new_admin_job_path
    assert_select "#job-repeat-card", 0
    post admin_jobs_path, params: { job: job_params.merge(title: "Quoted work") }
    assert_nil as_business(@business) { Job.find_by!(title: "Quoted work").anchored_series }, "ignored with Quotes on"
    get admin_job_path(job)
    assert_select "#series", 1, "a running series carries on"
  end

  test "Skip and Stop visits on the first job's page" do
    post admin_jobs_path, params: { job: job_params }
    job = last_job
    post skip_admin_job_series_path(job), params: { occurrence: 2 }
    assert_redirected_to admin_job_path(job, anchor: "series")
    assert_equal "Visit 2 skipped.", flash[:notice]
    post stop_admin_job_series_path(job), params: { after: "2027-01-21" }
    assert_match(/\AVisits stopped\. None are booked after [A-Z][a-z]{2} \d{1,2}, \d{4}\.\z/, flash[:notice], "a date, not <time> markup (#706)")
    assert_equal %w[scheduled cancelled scheduled cancelled], as_business(@business) { job.anchored_series.jobs.map(&:status) }
  end

  test "office access only; another business's series aren't found" do
    assert_permission_matrix(owner: true, admin: true, technician: false) { post admin_jobs_path, params: { job: job_params } }
    job = as_business(@business) { Job.where(occurrence: 1).order(:id).first! }
    assert_permission_matrix(owner: true, admin: true, technician: false) { post skip_admin_job_series_path(job), params: { occurrence: 3 } }
    assert_permission_matrix(technician: false) { post stop_admin_job_series_path(job), params: { after: "2027-01-20" } }

    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
    theirs = as_business(businesses(:two)) do
      client = Client.create!(display_name: "Theirs", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ])
      Job.create!(client:, title: "Their mowing")
    end
    assert_not_found_across_businesses { post skip_admin_job_series_path(theirs), params: { occurrence: 3 } }
    assert_not_found_across_businesses { post stop_admin_job_series_path(theirs), params: { after: "2027-01-20" } }
  end
end
