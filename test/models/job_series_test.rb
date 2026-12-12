require "test_helper"

# JOB-10: recurring quotes. Dates for each frequency and end (month ends, DST), making jobs ahead
# and catching up, idempotent runs, skipping, stopping, the "Your schedule" email and what's held
# back, billing each occurrence on its own and the series' figures agreeing with its invoices.
class JobSeriesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one) # New York
    @owner = users(:one)
    travel_to Time.utc(2027, 1, 4, 15) # Mon, Jan 4, 2027, 10 am in New York
    @today = Date.new(2027, 1, 4)
  end

  # Lawn care 1 × $85 (8.25% tax: $7.0125, so each occurrence's tax rounds), edging 2 × $10 with
  # $5 off the line.
  def recurring_quote(frequency: "weekly", starts_on: @today + 3, ends: "count", count: 12, ends_on: nil, discount: nil, approve: true, email: true, crew: nil, **series)
    @quote = as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ ({ kind: "email", value: "pat@example.com" } if email), { kind: "phone", value: "5550100100" } ].compact,
                              properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      quote = Quote.start(client:, created_by: @owner)
      quote.title = "Lawn care"
      quote.tax_rate_list = [ Pricing::TaxRate.new(name: "State", percent: "8.25") ]
      quote.set_discount("amount", discount) if discount
      quote.sync_line_items([ { "key" => "m", "name" => "Mowing", "quantity" => "1", "unit_price" => "85" },
                              { "key" => "e", "name" => "Edging", "quantity" => "2", "unit_price" => "10", "discount_kind" => "amount", "discount_value" => "5", "taxable" => "0" } ])
      quote.build_series(frequency:, starts_on:, ends:, occurrences_count: (count if ends == "count"), ends_on:, timing: "window", start_time: "08:00",
                         window_end_time: "10:00", duration_minutes: 90, crew_ids: crew || [ @owner.id ], **series)
      quote.save!
      if approve
        quote.mark_sent!(by: @owner, channel: "link")
        quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
      end
      quote.reload
    end
  end

  def series = as_business(@business) { @quote.reload.series }
  def jobs = as_business(@business) { series.jobs.reload.includes(:visits, :line_items).to_a }
  def dates = as_business(@business) { jobs.map { |job| job.visits.first.scheduled_on } }
  def figures = as_business(@business) { SeriesProgress.new(series).totals }
  def make_due(today = nil) = as_business(@business) { series.make_due!(today:) }

  def complete_and_bill(job)
    as_business(@business) do
      job.reload.complete!(by: @owner)
      invoice = Invoice.from_job!(job.reload, by: @owner)
      invoice.mark_sent!(by: @owner, channel: "link")
      invoice.reload
    end
  end

  # --- Dates ----------------------------------------------------------------------------------

  test "each frequency's dates, a monthly 31st on each month's last day, and each end" do
    as_business(@business) do
      weekly = JobSeries.new(frequency: "weekly", starts_on: Date.new(2027, 1, 7))
      assert_equal [ Date.new(2027, 1, 7), Date.new(2027, 1, 14), Date.new(2027, 1, 21) ], (1..3).map { weekly.date_of(_1) }
      fortnightly = JobSeries.new(frequency: "every_2_weeks", starts_on: Date.new(2027, 1, 7))
      assert_equal Date.new(2027, 2, 4), fortnightly.date_of(3)
      monthly = JobSeries.new(frequency: "monthly", starts_on: Date.new(2027, 1, 31))
      assert_equal [ Date.new(2027, 1, 31), Date.new(2027, 2, 28), Date.new(2027, 3, 31), Date.new(2027, 4, 30) ], (1..4).map { monthly.date_of(_1) }
      leap = JobSeries.new(frequency: "monthly", starts_on: Date.new(2028, 1, 31))
      assert_equal Date.new(2028, 2, 29), leap.date_of(2)
      quarterly = JobSeries.new(frequency: "months", interval_months: 3, starts_on: Date.new(2027, 1, 31))
      assert_equal [ Date.new(2027, 4, 30), Date.new(2027, 7, 31) ], [ quarterly.date_of(2), quarterly.date_of(3) ]

      assert_equal 12, JobSeries.new(frequency: "monthly", starts_on: Date.new(2027, 1, 5), ends: "count", occurrences_count: 12).planned_count
      assert_equal 6, JobSeries.new(frequency: "monthly", starts_on: Date.new(2027, 1, 5), ends: "date", ends_on: Date.new(2027, 6, 5)).planned_count
      assert_equal 5, JobSeries.new(frequency: "monthly", starts_on: Date.new(2027, 1, 5), ends: "date", ends_on: Date.new(2027, 6, 4)).planned_count
      assert_nil JobSeries.new(frequency: "monthly", starts_on: Date.new(2027, 1, 5), ends: "never").planned_count
    end
  end

  test "the client page and PDF summary says how often, from when, until when and each price" do
    recurring_quote(frequency: "monthly", starts_on: Date.new(2027, 1, 5), count: 12, approve: false)
    as_business(@business) do
      each = @quote.totals.total
      assert_equal "$107.01", each.format, "$85 + $7.01 tax + $15 edging"
      assert_equal "Monthly from Jan 5, 12 times; $107.01 each", series.summary
      series.update!(ends: "date", ends_on: Date.new(2027, 6, 5))
      assert_equal "Monthly from Jan 5 to Jun 5; $107.01 each", series.reload.summary
      series.update!(ends: "never", frequency: "months", interval_months: 3)
      assert_equal "Every 3 months from Jan 5, until stopped; $107.01 each", series.reload.summary
    end
  end

  test "a draft can't go out until its schedule is complete" do
    recurring_quote(approve: false, starts_on: nil)
    as_business(@business) do
      assert_equal "Choose the date of the first visit.", @quote.schedule_problem
      assert_not @quote.sendable?
      assert_raises(ArgumentError) { @quote.mark_sent!(by: @owner, channel: "link") }
      @quote.series.update!(starts_on: @today - 1)
      assert_equal "The first visit's date has passed. Choose a new one.", @quote.reload.schedule_problem
      @quote.series.update!(starts_on: @today, ends: "count", occurrences_count: nil)
      assert_equal "Say how many visits there are.", @quote.reload.schedule_problem
      @quote.series.update!(occurrences_count: 4)
      assert_nil @quote.reload.schedule_problem
      assert @quote.sendable?
    end
  end

  # --- Making jobs ----------------------------------------------------------------------------

  test "approval makes a job per occurrence 60 days ahead, each with the quote's lines and a visit with the crew and window" do
    recurring_quote(count: 12) # weekly from Thu, Jan 7
    assert_equal 9, jobs.size, "Jan 7 to Mar 4: everything within 60 days"
    assert_equal (0..8).map { @today + 3 + (7 * _1) }, dates
    job = jobs.third
    assert_equal "Lawn care (3 of 12)", job.title
    assert_equal [ 3, "scheduled" ], [ job.occurrence, job.status ]
    assert_equal [ [ "Mowing", 1, nil ], [ "Edging", 2, 5_00 ] ], as_business(@business) { job.line_items.to_a }.map { [ _1.name, _1.quantity.to_i, _1.discount_amount_cents ] }, "full quantities, the line's fixed discount kept"
    assert_equal as_business(@business) { @quote.totals.total.cents }, as_business(@business) { job.totals.total.cents }, "each occurrence is the quote's total"
    visit = as_business(@business) { job.visits.first.tap { _1.assignments.load } }
    assert_equal [ "window", 90, [ @owner.id ] ], [ visit.timing, visit.duration_minutes, visit.assignments.map(&:user_id) ]
    assert_equal "08:00", visit.starts_at.in_time_zone(@business.time_zone).strftime("%H:%M")
    as_business(@business) do
      assert_equal [ 0 ], @quote.line_items.map { _1.claimed_quantity.to_i }.uniq, "occurrences don't claim the quote's lines"
      assert_equal 0, JobClaim.where(job_id: jobs.map(&:id)).count
      assert_raises(Job::NotOpen) { Job.from_quote!(@quote, by: @owner) }
      assert_not Quote.with_work_to_do.exists?(id: @quote.id), "not on Home's Work not booked"
      assert_not @quote.shows_progress?
      assert_raises(Quote::WorkRefused) { @quote.drop_work!("m", by: @owner) }
    end
  end

  test "the quote's fixed discount comes off each occurrence in full, and a series with no end titles its jobs (3)" do
    recurring_quote(discount: "10", ends: "never")
    job = jobs.third
    assert_equal "Lawn care (3)", job.title
    assert_equal [ "amount", 10_00 ], [ job.discount_kind, job.discount_amount_cents ]
    as_business(@business) { assert_equal @quote.totals.total.cents, job.totals.total.cents }
  end

  test "making ahead always includes the next occurrence, and catching up never makes one dated before today" do
    recurring_quote(frequency: "months", interval_months: 3, starts_on: @today + 70, count: 4)
    assert_equal [ @today + 70 ], dates, "beyond 60 days, but it's the next one"
    assert_equal 0, make_due.size, "nothing more is due"

    # Archived for a while: nothing is made, then what passed meanwhile is missed, not made late.
    as_business(@business) { @quote.client.archive! }
    travel_to Time.utc(2027, 7, 1, 15) do
      assert_equal 0, make_due.size
      assert as_business(@business) { series.paused? }
      as_business(@business) { @quote.client.restore! }
      made = make_due
      assert_equal [ 3 ], made.map(&:occurrence), "the 2nd (Jun 15) is missed; the 3rd (Sep 15) is next"
      assert_equal [ 2 ], series.missed
      assert QuoteEvent.unscoped.exists?(quote_id: @quote.id, kind: "series_missed")
    end
  end

  test "runs are idempotent: again, from the nightly job, and later only what's newly due" do
    recurring_quote(count: 12)
    assert_equal 9, jobs.size
    assert_equal 0, make_due.size
    assert_no_difference(-> { Tenancy.across_businesses(reason: "test") { Job.count } }) { SeriesJobsJob.perform_now }
    travel_to Time.utc(2027, 1, 11, 15) do
      SeriesJobsJob.perform_now
      SeriesJobsJob.perform_now
      assert_equal 10, jobs.size, "Mar 11 came within 60 days"
    end
    assert_equal (1..10).to_a, jobs.map(&:occurrence)
  end

  test "the nightly job goes on past one business's failure, each business on its own" do
    recurring_quote(count: 12)
    one = @quote
    # Business one's series can't make its job now: no property chosen, and the client has two.
    as_business(@business) do
      one.client.properties.create!(address_line1: "9 Elm St")
      one.update_columns(property_id: nil)
    end
    @business, @owner = businesses(:two), users(:two)
    recurring_quote(count: 12)
    reported = []
    subscriber = Object.new.tap { |sub| sub.define_singleton_method(:report) { |error, **| reported << error } }
    Rails.error.subscribe(subscriber)

    travel_to(Time.utc(2027, 1, 11, 15)) { assert_nothing_raised { SeriesJobsJob.perform_now } }
    assert_equal [ ActiveRecord::RecordInvalid ], reported.map(&:class), reported.map(&:message).inspect
    assert_equal 10, jobs.size, "business two's series made its job"
    assert_equal 9, as_business(businesses(:one)) { one.series.jobs.count }
  ensure
    Rails.error.unsubscribe(subscriber) if subscriber
  end

  test "visits keep their clock time across daylight saving time" do
    recurring_quote(starts_on: Date.new(2027, 3, 4), count: 3) # Mar 14 2027 the clocks go forward
    travel_to(Time.utc(2027, 3, 1, 15)) { make_due }
    times = as_business(@business) { jobs.map { |job| job.visits.first.starts_at } }
    assert_equal [ "08:00" ], times.map { _1.in_time_zone(@business.time_zone).strftime("%H:%M") }.uniq
    assert_equal [ 13, 13, 12 ], times.map { _1.utc.hour }, "EST until Mar 14, then EDT"
  end

  test "an every-N-months series and a date end stop where they should" do
    recurring_quote(frequency: "weekly", starts_on: @today + 1, ends: "date", ends_on: @today + 15)
    assert_equal [ @today + 1, @today + 8, @today + 15 ], dates
    assert_equal "Lawn care (3 of 3)", jobs.last.title
    assert as_business(@business) { series.made_all? }
  end

  # --- The client hears once ------------------------------------------------------------------

  test "the client gets one Your schedule email; the made visits send no visit booked email and fire no visit_scheduled automation" do
    as_business(@business) do
      @business.update!(plan_overrides: { "features" => { "automations" => true }, "limits" => { "active_automations" => nil } })
      AutomationRule.create!(name: "Booked", trigger: "visit_scheduled", actions: [ { "type" => "notify_team", "team" => "office" } ])
    end
    recurring_quote(count: 4)
    as_business(@business) do
      assert_equal [ "visit_schedule" ], EmailMessage.where(to: "pat@example.com").pluck(:kind)
      assert_equal 0, AutomationRun.count
      assert_nil jobs.first.client_notice_due_at
      assert jobs.flat_map(&:visits).all?(&:client_up_to_date?), "what the client knows: the schedule"
      made = @quote.events.find_by!(kind: "series_jobs_made")
      assert made.data["held_back"]
      assert_equal 4, made.data["jobs"].size
      assert @quote.events.exists?(kind: "series_schedule_emailed")
      assert_equal [ true ], ClientEvent.where(kind: "visit_scheduled").map { _1.data["series"] }.uniq, "on the timeline, marked as the series'"
    end

    make_due
    as_business(@business) { assert_equal 1, EmailMessage.where(kind: "visit_schedule").count, "never twice" }

    # Later changes go as now.
    visit = as_business(@business) { jobs.first.visits.first }
    as_business(@business) { visit.reschedule!({ scheduled_on: @today + 4 }, by: @owner) }
    assert jobs.first.client_notice_due_at, "the move is emailed"
    assert_equal "changed", as_business(@business) { visit.reload.client_change_kind }
  end

  test "Your schedule lists the coming dates" do
    recurring_quote(count: 3)
    message = as_business(@business) { EmailMessage.find_by!(kind: "visit_schedule") }
    mail = VisitMailer.with(business_id: @business.id, to: "pat@example.com", series_id: series.id, email_message_id: message.id).schedule
    text = mail.text_part.body.to_s
    assert_match "Weekly from Jan 7, 3 times; $107.01 each", text
    assert_match "Thu, Jan 7 · Arrive 8–10 am", text
    assert_match "Thu, Jan 21 · Arrive 8–10 am", text
    assert_equal "Your schedule: Lawn care from #{@business.name}", mail.subject
  end

  test "with no email address the schedule isn't sent, and the history says why" do
    recurring_quote(count: 3, email: false)
    as_business(@business) do
      assert_equal 0, EmailMessage.where(kind: "visit_schedule").count
      assert_equal "the client has no email address", @quote.events.find_by!(kind: "series_schedule_not_emailed").data["reason"]
    end
  end

  # --- Skip and stop --------------------------------------------------------------------------

  test "skipping one not made yet means it's never made; skipping a made one cancels its job; a done one can't be skipped" do
    recurring_quote(count: 12)
    as_business(@business) { series.skip!(10, by: @owner) }
    travel_to Time.utc(2027, 1, 11, 15) do
      make_due
      assert_not_includes jobs.map(&:occurrence), 10
    end
    travel_to Time.utc(2027, 1, 18, 15) do
      make_due
      assert_includes jobs.map(&:occurrence), 11
    end

    second = jobs.second
    as_business(@business) { series.skip!(2, by: @owner) }
    assert_equal "cancelled", second.reload.status
    assert_equal [ 2, 10 ], series.skipped

    first = jobs.first
    as_business(@business) { first.complete!(by: @owner) }
    error = assert_raises(JobSeries::Refused) { as_business(@business) { series.skip!(1, by: @owner) } }
    assert_match "is done", error.message
    assert_raises(JobSeries::Refused) { as_business(@business) { series.skip!(13, by: @owner) } }
  end

  test "stopping makes no more jobs, cancels later ones not started, and the quote closes when the rest are done" do
    recurring_quote(count: 12)
    as_business(@business) { series.stop!(after: (@today + 10).iso8601, by: @owner) }
    assert_equal %w[scheduled scheduled cancelled], jobs.first(3).map(&:status)
    assert_equal [ "cancelled" ], jobs.drop(2).map(&:status).uniq
    travel_to(Time.utc(2027, 2, 1, 15)) { assert_equal 0, make_due.size }
    assert_not as_business(@business) { @quote.reload.closed? }

    as_business(@business) { jobs.first(2).each { |job| job.reload.complete!(by: @owner) } }
    assert as_business(@business) { @quote.reload.closed? }, "the series ended"
    as_business(@business) { jobs.first.reopen! }
    assert_not as_business(@business) { @quote.reload.closed? }, "a reopened job takes it back"
  end

  test "a bounded series closes its quote when every occurrence is done or skipped" do
    recurring_quote(count: 2)
    as_business(@business) { series.skip!(2, by: @owner) }
    assert_not as_business(@business) { @quote.reload.closed? }
    as_business(@business) { jobs.first.complete!(by: @owner) }
    assert as_business(@business) { @quote.reload.closed? }
  end

  test "erasing the client stops the series" do
    recurring_quote(count: 12)
    as_business(@business) { ClientErasure.new(@quote.client, by: @owner).erase! }
    assert series.stopped?
    assert_equal "client_erased", series.stop_reason
    travel_to(Time.utc(2027, 2, 1, 15)) { assert_equal 0, make_due.size }
  end

  # --- Billing --------------------------------------------------------------------------------

  test "each occurrence is billed on its own, per job line, at the quote's prices with its discounts, and its tax isn't a running total" do
    recurring_quote(count: 3, discount: "10")
    first, second = jobs.first(2)
    one = complete_and_bill(first)
    two = complete_and_bill(second)
    each = as_business(@business) { @quote.totals.total.cents }
    assert_equal [ each, each ], [ one.total_cents, two.total_cents ], "the same each time (no cent of rounding moves between them)"
    assert_equal [ 6_31, 6_31 ], [ one.tax_cents, two.tax_cents ], "8.25% of $75.00, rounded on each"
    assert_equal as_business(@business) { @quote.tax_cents }, one.tax_cents
    assert_equal [ "amount", 10_00 ], [ one.discount_kind, one.discount_amount_cents ], "the quote's fixed discount on each"
    assert_equal as_business(@business) { first.line_items.map(&:id).sort }, as_business(@business) { one.line_items.map(&:job_line_item_id).sort }
    assert as_business(@business) { one.line_items.all?(&:final) }
    assert_raises(WorkBilling::Refused) { as_business(@business) { Invoice.from_quote!(@quote.reload, by: @owner) } }
    assert_raises(WorkBilling::Refused) { as_business(@business) { WorkBilling.bill_progress!(jobs.third, by: @owner) } }
  end

  test "a series' Still expected and its invoices agree as occurrences are billed, skipped and changed" do
    recurring_quote(count: 3)
    each = as_business(@business) { @quote.totals.total.cents }
    assert_equal [ each * 3, 0, 0, each * 3, 0 ], figures.to_h.values_at(:approved, :not_going_ahead, :billed, :still_expected, :changes)

    one = complete_and_bill(jobs.first)
    assert_equal [ one.total_cents, each * 2 ], figures.to_h.values_at(:billed, :still_expected)

    # A draft counts as still expected until it's sent.
    draft = as_business(@business) { jobs.second.reload.complete!(by: @owner) && Invoice.from_job!(jobs.second.reload, by: @owner) }
    assert_equal [ one.total_cents, each * 2 ], figures.to_h.values_at(:billed, :still_expected)
    as_business(@business) { draft.reload.mark_sent!(by: @owner, channel: "link") }

    as_business(@business) { series.skip!(3, by: @owner) }
    totals = figures
    assert_equal [ each, each * 2, 0, 0 ], [ totals.not_going_ahead, totals.billed, totals.still_expected, totals.changes ]
    assert_equal totals.approved - totals.not_going_ahead + totals.changes - totals.billed, totals.still_expected
    billed = as_business(@business) { Invoice.where(id: InvoiceJob.where(job_id: jobs.map(&:id)).select(:invoice_id)).sum(:total_cents) }
    assert_equal billed, totals.billed, "Billed is what the sent invoices charged"
    assert as_business(@business) { @quote.reload.closed? }
  end

  test "after a stop, Still expected and the invoices still agree: each visit that won't happen counted once" do
    recurring_quote(count: 12)
    each = as_business(@business) { @quote.totals.total.cents }
    one = complete_and_bill(jobs.first) # Jan 7
    as_business(@business) { series.skip!(3, by: @owner) }
    error = assert_raises(JobSeries::Refused) { as_business(@business) { series.stop!(after: (@today - 1).iso8601, by: @owner) } }
    assert_equal "Choose today or a later date.", error.message
    as_business(@business) { series.stop!(after: (@today + 10).iso8601, by: @owner) } # keeps visits 1 and 2
    totals = figures
    assert_equal [ each * 12, each * 10, one.total_cents, each, 0 ], totals.to_h.values_at(:approved, :not_going_ahead, :billed, :still_expected, :changes),
                 "skipped 3 and the cancelled 3-9 aren't counted twice; 10-12 once"
    assert_equal totals.approved + totals.changes - totals.not_going_ahead - totals.billed, totals.still_expected
    assert_equal 1, as_business(@business) { series.occurrences_left }, "visit 2 is left to pay for"
    assert_equal each, as_business(@business) { @quote.reload.series_still_expected_cents }
    complete_and_bill(jobs.second)
    assert_equal [ 0, 0 ], [ figures.still_expected, as_business(@business) { series.occurrences_left } ]
  end

  test "Stop can't end the series before a visit that's done" do
    recurring_quote(count: 12)
    as_business(@business) { jobs.third.visits.first.complete!(by: @owner) } # Jan 21's visit, done early
    error = assert_raises(JobSeries::Refused) { as_business(@business) { series.stop!(after: (@today + 3).iso8601, by: @owner) } }
    assert_equal "A visit on Jan 21 is already done. Choose that day or later.", error.message
    assert_equal Date.new(2027, 1, 21), as_business(@business) { series.earliest_stop_date }
    as_business(@business) { series.stop!(after: "2027-01-21", by: @owner) }
    assert as_business(@business) { series.stopped? }
  end

  test "occurrences_left counts what's still to pay for; nil with no end" do
    recurring_quote(count: 4)
    as_business(@business) { series.skip!(4, by: @owner) }
    assert_equal 3, as_business(@business) { series.occurrences_left }
    complete_and_bill(jobs.first)
    assert_equal 2, as_business(@business) { series.occurrences_left }
    recurring_quote(ends: "never")
    assert_nil as_business(@business) { series.occurrences_left }
  end

  test "a skipped or stop-cancelled visit's job can't reopen, and one under way can't be skipped" do
    recurring_quote(count: 12)
    as_business(@business) { series.skip!(2, by: @owner) }
    error = assert_raises(Job::NotOpen) { as_business(@business) { jobs.second.reload.reopen! } }
    assert_match "was skipped", error.message
    as_business(@business) { series.stop!(after: (@today + 10).iso8601, by: @owner) }
    error = assert_raises(Job::NotOpen) { as_business(@business) { jobs.fourth.reload.reopen! } }
    assert_match "stopped before visit 4", error.message

    as_business(@business) { jobs.first.visits.first.start!(by: @owner) }
    error = assert_raises(JobSeries::Refused) { as_business(@business) { series.skip!(1, by: @owner) } }
    assert_match "is under way. Open the job", error.message
  end

  test "a repeating quote can't be approved once its first date has passed, by the client or staff" do
    recurring_quote(starts_on: @today + 3, count: 12, approve: false)
    as_business(@business) { @quote.mark_sent!(by: @owner, channel: "link") }
    travel_to(Time.utc(2027, 1, 20, 15)) do
      as_business(@business) do
        error = assert_raises(Quote::SchedulePassed) { @quote.reload.record_response!(:approve, signer_name: "Pat Lee") }
        assert_equal "The first visit date has passed. Ask #{@business.name} for an updated quote.", error.message
        assert_not @quote.reload.staff_can_approve?
        assert_raises(Quote::SchedulePassed) { @quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "Phone") }
        assert_equal "sent", @quote.reload.status
        assert_equal 0, JobSeries.find(series.id).jobs.count
      end
    end
  end

  test "a series that can't make its jobs tells the office once, shows why, and clears when it works" do
    recurring_quote(count: 12)
    technician = User.create!(email: "tech-series@example.com", password: "password123", first_name: "Tess", confirmed_at: Time.current)
    BusinessUser.create!(user: technician, business: @business, role: "technician")
    as_business(@business) do
      @quote.client.properties.create!(address_line1: "9 Elm St")
      @quote.update_columns(property_id: nil)
    end
    travel_to(Time.utc(2027, 1, 11, 15)) do
      2.times { SeriesJobsJob.perform_now }
      as_business(@business) do
        assert series.failing?
        assert_match "Property", series.failure
        assert_equal 1, @quote.events.where(kind: "series_failed").count, "once per failure streak"
        assert_equal 1, Notification.where(kind: "series_failed").count
        assert_includes Notification.where(kind: "series_failed").pluck(:user_id), @owner.id, "the office is told"
        assert_not Notification.exists?(kind: "series_failed", user_id: technician.id), "technicians aren't"
        @quote.update_columns(property_id: @quote.client.properties.first.id)
      end
      SeriesJobsJob.perform_now
      assert_not as_business(@business) { series.failing? }
      assert_equal 10, jobs.size
    end
  end

  test "the day-before reminders go out for series visits, but not on the day of the schedule email" do
    recurring_quote(starts_on: @today + 1, count: 3) # Tue, Jan 5: tomorrow
    reminders = -> { as_business(@business) { EmailMessage.where(kind: "visit_reminder").count } }
    travel_to(Time.utc(2027, 1, 4, 16)) { as_business(@business) { VisitReminders.send_due(@business) } } # 11 am
    assert_equal 0, reminders.call, "the schedule email today already listed tomorrow's visit"
    travel_to(Time.utc(2027, 1, 11, 16)) { as_business(@business) { VisitReminders.send_due(@business) } }
    assert_equal 1, reminders.call, "Jan 12's reminder"
  end

  test "the approval record and revision diffs keep the schedule" do
    recurring_quote(frequency: "monthly", starts_on: Date.new(2027, 1, 5), count: 12)
    as_business(@business) do
      snapshot = @quote.approval.snapshot
      assert_equal "Monthly from Jan 5, 12 times; $107.01 each", snapshot.dig("schedule", "summary")
      assert_equal [ "monthly", 12, "2027-01-05" ], snapshot["schedule"].values_at("frequency", "occurrences_count", "starts_on")
      changed = snapshot.deep_dup.tap { _1["schedule"]["summary"] = "Weekly from Jan 5, 12 times; $107.01 each" }
      assert_includes QuoteRevisionDiff.new(snapshot, changed).changes, "Schedule Monthly from Jan 5, 12 times; $107.01 each → Weekly from Jan 5, 12 times; $107.01 each"
    end
  end

  test "work added on site shows as a change, and is billed with its occurrence" do
    recurring_quote(count: 2)
    job = jobs.first
    as_business(@business) { job.add_site_line!(user: @owner, by: @owner, quantity: 1, name: "Hedge trim") }
    as_business(@business) { job.reload.complete!(by: @owner, prices: { job.line_items.find_by!(name: "Hedge trim").id => "20" }) }
    invoice = as_business(@business) { Invoice.from_job!(job.reload, by: @owner).tap { _1.mark_sent!(by: @owner, channel: "link") } }
    each = as_business(@business) { @quote.totals.total.cents }
    totals = figures
    assert_equal invoice.reload.total_cents, totals.billed
    assert_equal each + 21_65, invoice.total_cents, "$20 + 8.25% tax"
    assert_equal [ each, 21_65 ], [ totals.still_expected, totals.changes ]
  end

  test "a series with no end counts what's been made, and Approved is per occurrence" do
    recurring_quote(ends: "never")
    each = as_business(@business) { @quote.totals.total.cents }
    totals = figures
    assert_nil totals.approved
    assert_equal each * jobs.size, totals.still_expected
  end

  test "NTF-04's invoice the job works for each occurrence" do
    as_business(@business) do
      @business.update!(plan_overrides: { "features" => { "automations" => true }, "limits" => { "active_automations" => nil } })
      AutomationRule.create!(name: "Invoice it", trigger: "job_completed", actions: [ { "type" => "invoice_job", "mode" => "draft" } ])
    end
    recurring_quote(count: 2)
    jobs.each { |job| perform_enqueued_jobs(only: AutomationRunJob) { as_business(@business) { job.reload.complete!(by: @owner) } } }
    each = as_business(@business) { @quote.totals.total.cents }
    assert_equal [ each, each ], as_business(@business) { jobs.map { |job| job.invoices.sole.total_cents } }
  end

  # --- Tenancy ------------------------------------------------------------------------------

  test "another business's series aren't found" do
    recurring_quote(count: 2)
    as_business(businesses(:two)) do
      assert_nil JobSeries.find_by(id: series.id)
      assert_equal 0, JobSeries.make_all_due!
    end
  end

  test "#649: a new series starts with the only member who works visits, and with several, no one" do
    as_business(@business) do
      assert_equal [ @owner.id ], JobSeries.default_crew_ids(@business)
      assert_equal [ @owner.id ], JobSeries.new(business: @business).use_default_crew.crew_ids
      kept = JobSeries.new(business: @business, crew_ids: [ 42 ]).use_default_crew
      assert_equal [ 42 ], kept.crew_ids, "a crew already chosen is kept"

      tech = User.create!(email: "tech-#{SecureRandom.hex(4)}@example.com", password: "password123", first_name: "Tech", confirmed_at: Time.current)
      BusinessUser.create!(user: tech, business: @business, role: "technician")
      assert_equal [], JobSeries.default_crew_ids(@business)
      assert JobSeries.new(business: @business).use_default_crew.unassigned?
    end
  end
end
