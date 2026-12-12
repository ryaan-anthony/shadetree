require "test_helper"

# JOB-10: making a quote repeat in the builder, the staff quote page's Visits card (skip, stop,
# the figures), the client page and PDF, roles and tenancy.
class Admin::QuoteSeriesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one)
    @owner = users(:one)
    travel_to Time.utc(2027, 1, 4, 15)
    @today = Date.new(2027, 1, 4)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "email", value: "pat@example.com" } ],
                              properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.assign_attributes(title: "Lawn care")
      quote.tax_rate_list = []
      quote.sync_line_items([ { "key" => "m", "name" => "Mowing", "quantity" => "1", "unit_price" => "85" } ])
      quote.save!
      quote
    end
    sign_in @owner
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def series_params(**overrides)
    { frequency: "monthly", interval_months: "3", starts_on: "2027-01-05", ends: "count", occurrences_count: "12", ends_on: "",
      timing: "window", start_time: "08:00", window_end_time: "10:00", duration_hours: "1.5", crew_ids: [ "", @owner.id.to_s ] }.merge(overrides)
  end

  def save_builder(recurring: "1", series: series_params)
    patch admin_quote_path(@quote), params: { quote: { lock_version: as_business(@business) { @quote.reload.lock_version }, lines_present: "1", title: "Lawn care",
                                                       lines: { "0" => { key: "m", name: "Mowing", quantity: "1", unit_price: "85", taxable: "1" } },
                                                       recurring:, series: } }, as: :turbo_stream
  end

  def approve!
    as_business(@business) do
      @quote.reload.mark_sent!(by: @owner, channel: "link")
      @quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "Phone")
      @quote.reload
    end
  end

  test "the builder makes a quote repeat, shows what the client will see, and drops it when unticked" do
    get edit_admin_quote_path(@quote)
    assert_select "#quote-repeat-card input#quote-repeat[type=checkbox]:not([checked])"
    assert_select "#quote-repeat-fields input[name='quote[series][starts_on]']"

    save_builder(series: series_params(starts_on: ""))
    assert_response :success
    assert_select "turbo-stream[target=quote-repeat-summary] template", /Monthly, 12 times; \$85\.00 each.*Choose the date of the first visit/m
    assert as_business(@business) { @quote.reload.recurring? }

    save_builder
    series = as_business(@business) { @quote.reload.series }
    assert_equal [ "monthly", Date.new(2027, 1, 5), 12, "window", "08:00", "10:00", 90, [ @owner.id ] ],
                 [ series.frequency, series.starts_on, series.occurrences_count, series.timing, series.start_time, series.window_end_time, series.duration_minutes, series.crew_ids ]
    get edit_admin_quote_path(@quote)
    assert_select "input#quote-repeat[checked]"
    assert_select "#quote-repeat-summary", /Monthly from Jan 5, 12 times; \$85\.00 each/
    get preview_admin_quote_path(@quote)
    assert_select "#quote-repeat-summary-doc", /Repeats: Monthly from Jan 5, 12 times; \$85\.00 each/

    save_builder(recurring: "0")
    assert_not as_business(@business) { @quote.reload.recurring? }
    assert_equal 0, as_business(@business) { JobSeries.count }
  end

  test "#649: the only member who works visits is ticked; with several, no one is, and the builder, send page and quote page warn" do
    get edit_admin_quote_path(@quote)
    assert_select "input#repeat_crew_#{@owner.id}[checked]"
    save_builder
    assert_select "turbo-stream[target=quote-repeat-summary] template", text: /No one is assigned/, count: 0

    tech = member_with_role(:technician)
    as_business(@business) { @quote.reload.series.destroy! }
    get edit_admin_quote_path(@quote)
    assert_select "input#repeat_crew_#{@owner.id}:not([checked])"
    assert_select "input#repeat_crew_#{tech.id}:not([checked])"
    save_builder(series: series_params(crew_ids: [ "" ]))
    assert_select "turbo-stream[target=quote-repeat-summary] template", /No one is assigned to these visits, so they won't show on anyone's day/
    get new_admin_quote_send_path(@quote)
    assert_select "#quote-no-crew a[href=?]", edit_admin_quote_path(@quote, anchor: "quote-repeat-card")
    as_business(@business) { @quote.reload.mark_sent!(by: @owner, channel: "link") }
    get admin_quote_path(@quote)
    assert_select "#quote-no-crew", /No one is assigned to these visits.*Revise the quote/m

    as_business(@business) { @quote.series.update!(crew_ids: [ tech.id ]) }
    get admin_quote_path(@quote)
    assert_select "#quote-no-crew", 0
  end

  test "a repeating draft with no first date can't be sent" do
    save_builder(series: series_params(starts_on: ""))
    get new_admin_quote_send_path(@quote)
    assert_redirected_to edit_admin_quote_path(@quote)
    assert_equal "This quote repeats. Choose the date of the first visit.", flash[:alert]
  end

  test "the quote page shows the series, the figures, and staff skip a visit and stop the rest" do
    save_builder(series: series_params(frequency: "weekly", starts_on: "2027-01-07", occurrences_count: "4"))
    approve!
    get admin_quote_path(@quote)
    assert_response :success
    assert_select "#series h2", "Visits"
    assert_select "#series-visits li", 4
    assert_select "#series-visit-1 [data-status='occurrence:upcoming']", "Booked"
    assert_select "#quote-series-figures", /Approved\s*\$340\.00.*Billed so far\s*\$0\.00.*Still expected\s*\$340\.00/m
    assert_select "#quote-done-count", "0 of 4 done"
    assert_select "a[href=?]", new_admin_quote_job_path(@quote), count: 0
    assert_select "form[action=?]", admin_quote_invoices_path(@quote), count: 0
    assert_select "#quote-activity", /Visits started: Weekly from Jan 7, 4 times.*/m
    assert_select "#quote-activity", /“visit booked” emails and automations were held back/

    post skip_admin_quote_series_path(@quote), params: { occurrence: 2 }
    assert_redirected_to admin_quote_path(@quote, anchor: "series")
    follow_redirect!
    assert_select "#series-visit-2 [data-status='occurrence:skipped']"
    assert_select "#quote-series-figures", /Not going ahead\s*−\$85\.00.*Still expected\s*\$255\.00/m

    post stop_admin_quote_series_path(@quote), params: { after: "2027-01-15" }
    follow_redirect!
    assert_select "#series-visit-3 [data-status='occurrence:cancelled']"
    assert_select "#series-visit-4 [data-status='occurrence:cancelled']"
    assert_select "#series .card-subtitle, #series", /Stopped after/
    post stop_admin_quote_series_path(@quote), params: { after: "2027-01-15" }
    assert_equal "This series is already stopped.", flash[:alert]

    job = as_business(@business) { @quote.series.jobs.first }
    get admin_job_path(job)
    assert_select "h1", "Lawn care (1 of 4)"
    assert_match "visit 1 of 4 from", response.body
  end

  test "the client page shows the next visit, how many are done and what's been billed" do
    save_builder(series: series_params(frequency: "weekly", starts_on: "2027-01-07", occurrences_count: "4"))
    approve!
    job = as_business(@business) { @quote.series.jobs.first }
    as_business(@business) do
      job.complete!(by: @owner)
      Invoice.from_job!(job.reload, by: @owner).mark_sent!(by: @owner, channel: "link")
    end
    link = as_business(@business) { @quote.reload.client_link! }
    get client_link_path(link.token)
    assert_response :success
    assert_select "#quote-progress", 0, "QTE-09's view gives way to the schedule"
    assert_select "#quote-series h2", "Your schedule"
    assert_select "#series-done-count", "1 of 4 done"
    assert_select "#series-next", /Next visit\s*Thu, Jan 14/
    assert_select "#quote-series-totals", /Approved\s*\$340\.00.*Billed so far\s*\$85\.00.*Still expected\s*\$255\.00/m
    assert_select "#quote-repeat-summary-doc", /Weekly from Jan 7, 4 times; \$85\.00 each/
    assert_no_match "Gate code", response.body
  end

  test "#651: the email says it repeats, the approval dialog shows the commitment, and the approval names the first visit" do
    save_builder(series: series_params(frequency: "weekly", starts_on: "2027-01-07", occurrences_count: "4"))
    with_fake_pdf_renderer do
      post admin_quote_send_path(@quote), params: { quote_send: { to: "pat@example.com", subject: "Your quote", message: "Hi Pat" } }
      perform_enqueued_jobs
    end
    mail = ActionMailer::Base.deliveries.last
    assert_match "Repeats: Weekly from Jan 7, 4 times; $85.00 each", mail.text_part.body.to_s
    assert_no_match "Total:", mail.text_part.body.to_s
    assert_match "Weekly from Jan 7, 4 times; $85.00 each", mail.html_part.body.to_s

    link = as_business(@business) { @quote.reload.client_link! }
    sign_out :user # signed in, staff see the buttons inert
    get client_link_path(link.token)
    assert_select "#quote-approve", /Lawn care · \$85\.00 each visit · 4 × \$85\.00 = \$340\.00/
    as_business(@business) { @quote.series.update!(ends: "never") }
    get client_link_path(link.token)
    assert_select "#quote-approve", /Lawn care · \$85\.00 each visit, until stopped/
    as_business(@business) { @quote.series.update!(ends: "count") }

    with_fake_pdf_renderer do
      post approve_client_quote_path(link.token), params: { version: as_business(@business) { @quote.reload.lock_version }, quote_response: { signer_name: "Pat Lee", terms_accepted: "1" } }
      follow_redirect!
      assert_select "#quote-next-steps", "#{@business.name} has your approval. Your first visit is booked for Thursday, January 7."
      perform_enqueued_jobs
    end
    approved = ActionMailer::Base.deliveries.find { _1.subject.start_with?("You approved") }
    assert_match "Your first visit is booked for Thursday, January 7.", approved.text_part.body.to_s
  end

  test "office access manages series; technicians can't, and see each job's visits as now" do
    save_builder(series: series_params(frequency: "weekly", starts_on: "2027-01-05", occurrences_count: "4"))
    approve!
    assert_permission_matrix(owner: true, admin: true, technician: false) { post skip_admin_quote_series_path(@quote), params: { occurrence: 4 } }
    assert_permission_matrix(technician: false) { post stop_admin_quote_series_path(@quote), params: { after: "2027-01-20" } }

    tech = member_with_role(:technician)
    job = as_business(@business) { @quote.series.jobs.first }
    as_business(@business) { job.visits.first.reschedule!({ assignee_ids: [ tech.id ] }, by: @owner) }
    sign_in tech
    post switch_admin_business_path, params: { business: @business.uid }
    travel_to(Time.utc(2027, 1, 5, 15)) do
      get admin_my_day_path
      assert_response :success
      assert_select "li[id^=my-visit-]", /Lawn care \(1 of 4\)/
    end
  end

  test "once the first date has passed, the client and staff are told to update the quote instead of approving it" do
    save_builder(series: series_params(frequency: "weekly", starts_on: "2027-01-07", occurrences_count: "4"))
    as_business(@business) { @quote.reload.mark_sent!(by: @owner, channel: "link") }
    link = as_business(@business) { @quote.reload.client_link! }
    travel_to(Time.utc(2027, 1, 8, 15)) do
      get admin_quote_path(@quote)
      assert_select "#quote-schedule-passed", /has passed, so this quote can't be approved as is/
      post admin_quote_approval_path(@quote), params: { quote_response: { signer_name: "Pat Lee", message: "Phone" } }
      assert_match "can't be marked approved: The first visit date has passed.", flash[:alert]
      sign_out @owner
      get client_link_path(link.token)
      assert_select "#quote-schedule-passed", "The first visit date has passed. Ask #{@business.name} for an updated quote."
      post approve_client_quote_path(link.token), params: { version: as_business(@business) { @quote.reload.lock_version }, quote_response: { signer_name: "Pat Lee", terms_accepted: "1" } }
      assert_redirected_to client_link_path(link.token)
      assert_equal "The first visit date has passed. Ask #{@business.name} for an updated quote.", flash[:alert]
      assert_equal "sent", as_business(@business) { @quote.reload.status }
    end
  end

  test "the Stop dialog starts at the earliest date it accepts, and a failing series says why" do
    save_builder(series: series_params(frequency: "weekly", starts_on: "2027-01-07", occurrences_count: "4"))
    approve!
    as_business(@business) { @quote.series.update_columns(failed_at: Time.current, failure: "Property is needed: choose where the work happens.") }
    get admin_quote_path(@quote)
    assert_select "#series_stop_after[min='2027-01-04'][value='2027-01-04']"
    assert_select "#series-failing", /Property is needed/
  end

  test "another business's series aren't found" do
    theirs = as_business(businesses(:two)) do
      client = Client.create!(display_name: "Zed", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ])
      quote = Quote.create!(client:, title: "Theirs")
      quote.sync_line_items([ { "key" => "x", "name" => "Theirs", "quantity" => "1", "unit_price" => "10" } ])
      quote.build_series(frequency: "weekly", starts_on: @today + 1, ends: "count", occurrences_count: 3)
      quote.save!
      quote.update_columns(status: "approved")
      quote
    end
    assert_not_found_across_businesses { post skip_admin_quote_series_path(theirs), params: { occurrence: 1 } }
    assert_not_found_across_businesses { post stop_admin_quote_series_path(theirs), params: { after: "2027-02-01" } }
    assert_nil as_business(businesses(:two)) { theirs.series.reload.stopped_at }
  end

  test "PAY-07: a repeating quote takes a deposit up to its Still expected, and both pages show it apart from the figures" do
    save_builder
    approve!
    get admin_quote_path(@quote)
    assert_select "#quote-take-deposit-dialog .help", /Each visit is \$85\.00\. At most \$1,020\.00/, "12 visits × $85"
    assert_select "#quote-take-deposit-dialog select#deposit-kind option[value=percent]", "% of one visit"
    post admin_quote_deposits_path(@quote), params: { amount: "100", deposit_kind: "amount" }
    deposit = as_business(@business) { Invoice.where(kind: "deposit").sole }
    as_business(@business) do
      deposit.mark_sent!(by: @owner, channel: "link")
      deposit.reload.record_payment!(by: @owner, amount: "100", received_on: @business.today, payment_method: "cash")
    end
    get admin_quote_path(@quote)
    assert_select "#quote-series-figures [data-figure=still-expected]", "$1,020.00", "before deposits"
    assert_select "#quote-series-figures-deposits [data-figure=deposit-left]", "$100.00"
    get client_link_path(as_business(@business) { @quote.client_link! }.token)
    assert_select "#quote-series-totals-deposits", /Deposits paid\s*\$100\.00/
  end
end
