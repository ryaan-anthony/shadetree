require "test_helper"

# JOB-13 (#650): with Quotes off, a job repeats. The job is occurrence 1; later ones take a copy of
# its work, made, skipped, stopped and billed as a quote's series (JOB-10). The client's record is
# the "Your schedule" email, with the price of each visit.
class JobSeriesFromJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one) # New York
    @business.update!(quotes_enabled: false)
    @owner = users(:one)
    travel_to Time.utc(2027, 1, 4, 15) # Mon, Jan 4, 2027, 10 am in New York
    @today = Date.new(2027, 1, 4)
  end

  # Weekly mowing, 1 × $85 taxed at 8.25%, and edging 2 × $10 untaxed: $112.01 a visit.
  def repeating_job(count: 4, email: true, ends: "count", **params)
    as_business(@business) do
      client = Client.create!(display_name: "Dale's client", contact_methods_attributes: [ ({ kind: "email", value: "client@example.com" } if email), { kind: "phone", value: "5550100100" } ].compact,
                              properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      job = Job.new(client:, property: client.properties.first, title: "Weekly mowing", created_by: @owner, instructions: "Side gate",
                    tax_rates: [ { "name" => "State", "percent" => "8.25" } ])
      job.line_items.build(name: "Mowing", quantity: 1, unit_price_cents: 85_00, taxable: true, position: 0)
      job.line_items.build(name: "Edging", quantity: 2, unit_price_cents: 10_00, taxable: false, position: 1)
      @series = JobSeries.for_job(job, { frequency: "weekly", starts_on: (@today + 3).iso8601, ends:, occurrences_count: count.to_s,
                                         timing: "window", start_time: "08:00", window_end_time: "10:00", **params })
      @series.start_for_job!(by: @owner)
      @job = job.reload
      @series.reload
    end
  end

  def jobs = as_business(@business) { @series.jobs.reload.includes(:visits, :line_items).to_a }

  test "the job is the first visit; the next ones within 60 days copy its work, crew and window" do
    repeating_job(count: 12)
    as_business(@business) do
      made = jobs
      assert_equal @job, made.first
      assert_equal [ 1, "Weekly mowing (1 of 12)" ], [ @job.occurrence, @job.title ]
      assert_equal (1..9).to_a, made.map(&:occurrence), "Jan 7 to Mar 4, plus none past it: 60 days from Jan 4 reach Mar 5"
      third = made.third
      assert_equal [ "Weekly mowing (3 of 12)", @today + 17, [ @owner.id ] ], [ third.title, third.visits.first.scheduled_on, third.visits.first.assignee_ids ]
      assert_equal "08:00", third.visits.first.start_time
      assert_equal [ [ "Mowing", 1, 85_00 ], [ "Edging", 2, 10_00 ] ], third.line_items.map { [ _1.name, _1.quantity.to_i, _1.unit_price_cents ] }
      assert_equal [ "Side gate", @job.property, nil ], [ third.instructions, third.property, third.quote ]
      assert_equal "$112.01", third.totals.total.format
    end
  end

  test "changing or completing the first job doesn't change the visits still to come" do
    repeating_job(count: 12)
    as_business(@business) do
      @job.line_items.first.update!(quantity: 3)
      @job.update!(title: "Mowing and more")
    end
    travel_to(Time.utc(2027, 3, 1, 15)) { as_business(@business) { @series.make_due! } }
    last = jobs.last
    assert_equal [ "Weekly mowing (#{last.occurrence} of 12)", 1 ], [ last.title, as_business(@business) { last.line_items.first.quantity.to_i } ]
  end

  test "the client gets one Your schedule email, with each visit's price, and no visit booked emails" do
    repeating_job(count: 3)
    as_business(@business) do
      message = EmailMessage.sole
      assert_equal [ "visit_schedule", @job ], [ message.kind, message.related ]
      assert_equal %w[series_jobs_made series_schedule_emailed series_started], @series.history.map { _1["kind"] }.sort
      assert_nil @series.history.find { _1["kind"] == "series_schedule_emailed" }["to"], "no address in the history"
      mail = VisitMailer.with(business_id: @business.id, to: "client@example.com", series_id: @series.id, email_message_id: message.id).schedule
      text = mail.text_part.body.to_s
      assert_match "Weekly from Jan 7, 3 times; $112.01 each", text
      assert_match "4 Oak Rd", text
      assert_no_match "what's been billed", text, "there's no quote page to link to"
      assert_equal "Your schedule: Weekly mowing from #{@business.name}", mail.subject
    end
  end

  test "with no email address, the history says why" do
    repeating_job(email: false)
    assert_equal "the client has no email address", @series.history.find { _1["kind"] == "series_schedule_not_emailed" }["reason"]
  end

  test "skip, stop and the nightly run work as a quote's series" do
    repeating_job(count: 12)
    as_business(@business) do
      @series.skip!(2, by: @owner)
      assert_equal "cancelled", jobs.second.status
      @series.stop!(after: @today + 17, by: @owner)
      assert_equal %w[scheduled cancelled scheduled cancelled cancelled], jobs.first(5).map(&:status), "Jan 21 is the last"
    end
    travel_to(Time.utc(2027, 3, 1, 15)) { as_business(@business) { assert_equal 0, JobSeries.make_all_due! } }
    assert_equal %w[occurrence_skipped series_stopped], @series.reload.history.map { _1["kind"] }.last(2)
  end

  test "the nightly run carries on with Quotes back on" do
    repeating_job(ends: "never")
    as_business(@business) do
      @business.update!(quotes_enabled: true)
      count = jobs.size
      travel_to(Time.utc(2027, 1, 11, 15)) { assert_equal 1, JobSeries.make_all_due! }
      assert_equal count + 1, jobs.size
      assert_equal "Weekly mowing (#{count + 1})", jobs.last.title
    end
  end

  test "each visit is billed on its own and counts its client as served (BIL-02)" do
    repeating_job(count: 3)
    as_business(@business) do
      assert_equal 3, UsageEvent.where(kind: "visit_scheduled").count
      assert_equal 1, UsagePeriod.for(@business).clients_served
      job = jobs.second
      job.complete!(by: @owner)
      invoice = Invoice.from_job!(job.reload, by: @owner)
      assert_equal [ "$112.01", [ job ] ], [ invoice.totals.total.format, invoice.jobs.to_a ]
    end
  end

  test "an incomplete schedule saves nothing; a job's Repeat card shows only with Quotes off and before it's booked" do
    as_business(@business) do
      client = Client.create!(display_name: "Rosa's client", contact_methods_attributes: [ { kind: "phone", value: "5550100101" } ])
      job = Job.new(client:, title: "Cleaning")
      series = JobSeries.for_job(job, { frequency: "every_2_weeks", starts_on: "" })
      assert_equal "Choose the date of the first visit.", series.problem
      assert job.repeatable?
      @business.update!(quotes_enabled: false)
      job.save!
      assert job.reload.repeatable?, "nothing saved with the incomplete schedule"
      Visit.schedule_all!([ job.visits.build(scheduled_on: @today + 1) ], by: @owner)
      assert_not job.reload.repeatable?, "already booked"
      @business.update!(quotes_enabled: true)
      assert_not Job.new(client:, title: "x").repeatable?, "with Quotes on, the quote repeats"
    end
  end

  test "erasing the client stops the series and forgets its copy of the work" do
    repeating_job(count: 12)
    as_business(@business) { ClientErasure.new(@job.client, by: @owner).erase! }
    @series.reload
    assert_equal [ true, "client_erased", {}, [] ], [ @series.stopped?, @series.stop_reason, @series.template, @series.history ]
  end

  test "deleting the business deletes its repeating jobs and their series" do
    repeating_job
    BusinessDeletion.run!(@business)
    Tenancy.across_businesses(reason: "test") { assert_not JobSeries.exists?(@series.id) }
  end

  test "another business's series aren't found" do
    repeating_job
    as_business(businesses(:two)) do
      assert_nil JobSeries.find_by(id: @series.id)
      assert_equal 0, JobSeries.make_all_due!
    end
  end
end
