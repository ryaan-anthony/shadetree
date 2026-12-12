require "test_helper"

# JOB-11: timers and typed entries, rounding, the work log they write (JOB-09), both over-estimate
# settings, changes after completion, the invoice lock and a void, history, and the figures
# (ADR 0031: Still expected is a progress invoice's Left to bill) after every change.
class TimeTrackingTest < ActiveSupport::TestCase
  include PermissionHelpers
  setup do
    @business = businesses(:one)
    @owner = users(:one)
    @marcus = member_with_role(:technician).tap { _1.update!(first_name: "Marcus") }
    @riley = member_with_role(:technician).tap { _1.update!(first_name: "Riley") }
    as_business(@business) { @business.update!(auto_create_jobs: false, quote_expiry_days: 30) }
  end

  teardown { assert_empty as_business(@business) { JobClaim.unreconciled_lines.pluck(:id) }, "claimed = the sum of live claims" }

  # An approved quote: pruning, 5 hours at $80 (estimated 5), and gutters; a job taking `hours` of
  # the pruning, with a visit both technicians are on.
  def setup_job(hours: 5, quote_hours: 5, tax: 10)
    as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "email", value: "pat@example.com" } ],
                              properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      @quote = Quote.start(client:, created_by: @owner)
      @quote.tax_rate_list = tax ? [ Pricing::TaxRate.new(name: "State", percent: tax) ] : []
      @quote.sync_line_items([ { "key" => "p", "name" => "Pruning", "quantity" => quote_hours.to_s, "unit" => "hour", "unit_price" => "80" },
                               { "key" => "g", "name" => "Gutters", "quantity" => "1", "unit_price" => "200" } ])
      @quote.save!
      @quote.mark_sent!(by: @owner, channel: "link")
      @quote.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "By phone")
      lines = @quote.reload.line_items.index_by(&:key)
      @job = Job.from_quote!(@quote, by: @owner, picks: { lines["p"].id => hours.to_s, lines["g"].id => "1" })
      @pruning = @job.line_items.find_by!(name: "Pruning")
      @visit = @job.visits.new(scheduled_on: @business.today, timing: "exact", start_time: "09:00", duration_minutes: 60,
                               assignee_ids: [ @marcus.id, @riley.id ]).tap { _1.schedule!(by: @owner) }
    end
  end

  def at(clock, day: 0) = @business.local_time(@business.today - 1 + day, clock)
  def add(user, from, to, by: user, visit: @visit, line: nil)
    as_business(@business) { TimeTracking.add!(visit.reload, user:, by:, started_at: at(from), stopped_at: at(to), line:) }
  end
  def logged(line = @pruning) = as_business(@business) { WorkEntry.where(job_line_item_id: line.id).sum(:quantity).to_d }
  def complete! = as_business(@business) { @job.reload.complete!(by: @owner) }
  def send!(invoice) = as_business(@business) { invoice.reload.mark_sent!(by: @owner, channel: "link") && invoice.reload }
  def bill! = send!(as_business(@business) { WorkBilling.bill_job!(@job.reload, by: @owner, discount: "all") })

  def assert_one_figure(message)
    as_business(@business) do
      sums = @quote.reload.progress.totals
      assert_equal sums.still_expected, sums.approved + sums.added - sums.not_going_ahead - sums.shortfall - sums.billed - sums.extra_discount, message
      assert_equal sums.still_expected, @quote.progress.forward_cents, "#{message}: Still expected is Left to bill"
      sums
    end
  end

  def approve!(order)
    as_business(@business) do
      @business.update!(staff_approve_change_orders: true)
      order.reload.mark_sent!(by: @owner, channel: "link") if order.reload.draft?
      order.reload.record_response!(:approve, by: @owner, signer_name: "Pat Lee", message: "phone")
    end
  end
  def waiting = as_business(@business) { @quote.reload.waiting_change_order }
  def summary = as_business(@business) { waiting&.summary }
  def edit(entry, to) = as_business(@business) { TimeTracking.edit!(entry.reload, by: @owner, started_at: at("08:00"), stopped_at: at(to), line: @pruning) }

  # #643: the Complete dialog's hours ({ line => hours }), as the office confirms them.
  def complete_with(hours)
    by_id = hours.to_h { |line, value| [ line.id, value ] }
    as_business(@business) { @job.reload.complete!(by: @owner, hours: by_id) }
  end
  def bill_lines = as_business(@business) { WorkBilling.bill_job!(@job.reload, by: @owner, discount: "all").line_items.to_h { [ _1.name, _1.quantity.to_d ] } }

  test "#643 no timer (Rapid Rooter): the hours start at what was booked and bill it; another figure is office time with history" do
    setup_job(hours: 2)
    assert_equal 2, as_business(@business) { TimeTracking.completion_hours(@pruning.reload, @job.reload.done_so_far[@pruning.id]) }
    complete_with(@pruning => "2")
    assert_equal 2, bill_lines["Pruning"], "what was booked, not 0"
    assert_empty as_business(@business) { TimeEntry.where(job_id: @job.id) }, "nothing different, nothing written"

    setup_job(hours: 2)
    complete_with(@pruning => "2.5")
    entry = as_business(@business) { TimeEntry.where(job_id: @job.id).sole }
    assert_equal [ @owner.id, 9000, "added" ], [ entry.user_id, entry.seconds, as_business(@business) { entry.changes_made.sole.action } ]
    assert_equal 2.5, as_business(@business) { TimeTracking.tracked_hours(@pruning.reload) }
    assert_equal 2.5, bill_lines["Pruning"], "within the estimate (the quote's 3 h free): billed"
  end

  test "#643 a short timer (Summit): 1 minute tracks 0 h; typing the real hour adds the rest as office time" do
    setup_job(hours: 1)
    add(@marcus, "09:00", "09:01")
    assert_equal 0, as_business(@business) { TimeTracking.tracked_hours(@pruning.reload) }
    error = assert_raises(TimeTracking::Refused) { complete_with(@pruning => "1.1") }
    assert_match "steps of 15 minutes", error.message
    complete_with(@pruning => "1")
    assert_equal 1, bill_lines["Pruning"]
    assert_one_figure("short timer")
  end

  test "#643 rounding to 1 minute takes any minute; less than tracked is refused; no visit confirms as typed" do
    setup_job(hours: 2)
    as_business(@business) { @business.update!(time_rounding_minutes: 1) }
    add(@marcus, "09:00", "10:00")
    error = assert_raises(TimeTracking::Refused) { complete_with(@pruning => "0.5") }
    assert_match "To bill less, change its time under Time", error.message
    complete_with(@pruning => "1.1") # 66 minutes
    assert_equal 1.1, bill_lines["Pruning"]

    setup_job(hours: 2)
    as_business(@business) { @visit.reload.destroy! }
    complete_with(@pruning => "1.5")
    assert_equal 1.5, bill_lines["Pruning"], "no visit to put time on: confirmed as typed"
  end

  test "#643 bill actual hours: hours typed past the estimate bill on the Extra hours line" do
    setup_job(hours: 5)
    as_business(@business) { @business.update!(time_over_estimate: "bill_actual") }
    complete_with(@pruning => "6")
    assert_equal({ "Pruning" => 5, "Gutters" => 1, "Pruning: extra hours" => 1 }, bill_lines)
    assert_one_figure("bill actual")
  end

  test "rounding: each interval and its edges, nearest, a half up" do
    { 1 => [ [ 221 * 60 + 29, "3.6833" ], [ 221 * 60 + 30, "3.7" ] ], 5 => [ [ 152 * 60, "2.5" ], [ 153 * 60 - 1, "2.5833" ] ],
      6 => [ [ 2 * 60 + 59, "0" ], [ 3 * 60, "0.1" ] ], 10 => [ [ 4 * 60 + 59, "0" ], [ 5 * 60, "0.1667" ] ],
      15 => [ [ 221 * 60, "3.75" ], [ 7 * 60 + 29, "0" ], [ 7 * 60 + 30, "0.25" ] ], 30 => [ [ 14 * 60 + 59, "0" ], [ 15 * 60, "0.5" ], [ 45 * 60 - 1, "0.5" ] ] }.each do |minutes, cases|
      cases.each { |seconds, hours| assert_equal hours.to_d, TimeTracking.rounded_hours(seconds, minutes), "#{seconds}s at #{minutes} minutes" }
    end
  end

  test "start and stop; several timers on a visit; one running per person; the log takes the rounded hours" do
    setup_job
    travel_to at("09:00", day: 1) do
      as_business(@business) do
        TimeTracking.start!(@visit, user: @marcus)
        TimeTracking.start!(@visit, user: @riley)
        assert_equal 2, TimeEntry.running.count, "several timers on one visit"
        assert_raises(TimeTracking::Refused) { TimeTracking.start!(@visit, user: @marcus) }
      end
    end
    travel_to at("12:41", day: 1) do
      as_business(@business) { TimeTracking.stop!(TimeEntry.running.find_by!(user: @marcus), by: @marcus) }
    end
    assert_equal "3.75".to_d, logged, "3h41m at 15 minutes"
    entry = as_business(@business) { WorkEntry.where(job_line_item_id: @pruning.id).sole }
    assert_equal [ "time", @marcus.id, @visit.id ], [ entry.source, entry.user_id, entry.visit_id ]
    travel_to(at("10:00", day: 1)) { as_business(@business) { TimeTracking.stop!(TimeEntry.running.find_by!(user: @riley), by: @riley) } }
    assert_equal "4.75".to_d, logged
  end

  test "each technician's entries on a visit add up before rounding once; starting elsewhere stops the other timer" do
    setup_job
    add(@marcus, "09:00", "09:08") # 8 minutes alone rounds to 0.25
    assert_equal "0.25".to_d, logged
    add(@marcus, "10:00", "10:05") # 13 minutes together: still 0.25
    assert_equal "0.25".to_d, logged
    add(@marcus, "11:00", "11:05") # 18: 0.25 (a half up starts at 22.5)
    add(@marcus, "12:00", "12:05") # 23: 0.5
    assert_equal "0.5".to_d, logged
    assert_equal [ "0.25", "0.25" ], as_business(@business) { WorkEntry.order(:id).pluck(:quantity).map { _1.to_d.to_s("F") } }, "only the differences, appended"

    other = as_business(@business) { @job.visits.new(scheduled_on: @business.today + 1, timing: "anytime", assignee_ids: [ @marcus.id ]).tap { _1.schedule!(by: @owner) } }
    travel_to(at("09:00", day: 1)) { as_business(@business) { TimeTracking.start!(@visit, user: @marcus) } }
    travel_to(at("09:30", day: 1)) { as_business(@business) { TimeTracking.start!(other, user: @marcus) } }
    assert_equal [ other.id ], as_business(@business) { TimeEntry.running.pluck(:visit_id) }
    assert_equal "1.0".to_d, logged, "the stopped timer counts: 23 + 30 minutes rounds to 1"
  end

  test "edits and removal keep who, when and the previous value; the log follows" do
    setup_job
    entry = add(@marcus, "09:00", "11:00")
    as_business(@business) { TimeTracking.edit!(entry, by: @owner, started_at: at("09:00"), stopped_at: at("12:00"), line: @pruning) }
    assert_equal 3, logged
    change = as_business(@business) { entry.changes_made.last }
    assert_equal [ "edited", @owner.id, at("11:00") ], [ change.action, change.user_id, change.previous_stopped_at ]
    as_business(@business) { TimeTracking.remove!(entry.reload, by: @marcus) }
    assert_equal 0, logged
    assert_equal %w[added edited removed], as_business(@business) { entry.changes_made.map(&:action) }
    assert_equal [ 2, 1, -3 ], as_business(@business) { WorkEntry.order(:id).pluck(:quantity).map(&:to_i) }
  end

  test "overlapping typed entries are allowed, and found for a warning" do
    setup_job
    add(@marcus, "09:00", "11:00")
    second = add(@marcus, "10:00", "12:00")
    assert_equal 1, as_business(@business) { TimeTracking.overlaps(second).size }
  end

  test "a timer left running stops at 12 hours, marked to check; one started offline keeps the phone's time, up to 24 hours" do
    setup_job
    # The phone's clock is 3 hours slow: what counts is how long the start waited (30 minutes).
    travel_to(at("07:00", day: 1)) { as_business(@business) { TimeTracking.start!(@visit, user: @marcus, at: (Time.current - 210.minutes).iso8601, sent: (Time.current - 3.hours).iso8601) } }
    entry = as_business(@business) { TimeEntry.sole }
    assert entry.offline
    assert_equal at("06:30", day: 1), entry.started_at
    travel_to(at("22:00", day: 1)) { as_business(@business) { TimeTracking.stop!(entry, by: nil, limit: true) } }
    entry.reload
    assert entry.check_time
    assert_equal at("18:30", day: 1), entry.stopped_at
    assert_equal 12, logged
    assert_equal [ nil ], as_business(@business) { entry.changes_made.where(action: "stopped").pluck(:user_id) }, "stopped by itself"
  end

  test "cap at estimate: done is what the job booked plus what's free; the extra is QTE-10's overrun change order" do
    setup_job(hours: 4, quote_hours: 5) # estimate: 4 booked + 1 free
    add(@marcus, "08:00", "14:30") # 6.5 h
    as_business(@business) { Job.find(@job.id).offer_work_done!(by: @owner) } # what the after-commit hook does
    complete!
    assert_equal "5.0".to_d, as_business(@business) { @pruning.reload.quantity }, "capped at the estimate"
    order = as_business(@business) { @quote.reload.waiting_change_order }
    assert_equal [ "Pruning: 5 to 6.5" ], as_business(@business) { order.summary }
    assert_one_figure("capped")

    add(@riley, "09:00", "09:30") # after completion, until invoiced
    assert_equal "5.0".to_d, as_business(@business) { @pruning.reload.quantity }
    assert_equal [ "Pruning: 5 to 7" ], as_business(@business) { order.reload.summary }, "the overrun grows"
    assert_one_figure("more time after completion")
  end

  test "bill actual hours: the extra bills on an Extra hours line, recomputed on every change until invoiced, then locked; a void unlocks" do
    setup_job(hours: 5)
    as_business(@business) { @business.update!(time_over_estimate: "bill_actual") }
    entry = add(@marcus, "08:00", "14:00") # 6 h against 5
    assert_nil as_business(@business) { @quote.reload.waiting_change_order }, "no change order"
    complete!
    extra = as_business(@business) { JobLineItem.find_by!(extra_hours_for_id: @pruning.id) }
    assert_equal [ "Pruning: extra hours", 1, 80_00, "bill_actual" ], [ extra.name, extra.quantity.to_i, extra.unit_price_cents, @pruning.reload.over_estimate ]
    assert_equal 5, @pruning.quantity.to_i
    assert_nil as_business(@business) { @quote.reload.waiting_change_order }
    sums = assert_one_figure("extra hours")
    assert_equal 88_00, sums.changes, "the extra hours, with tax, read as work added"

    as_business(@business) { TimeTracking.edit!(entry, by: @owner, started_at: at("08:00"), stopped_at: at("15:30"), line: @pruning) }
    assert_equal "2.5".to_d, extra.reload.quantity
    as_business(@business) { TimeTracking.edit!(entry, by: @owner, started_at: at("08:00"), stopped_at: at("12:00"), line: @pruning) }
    assert_nil as_business(@business) { JobLineItem.find_by(id: extra.id) }, "under the estimate: no extra line"
    assert_equal 4, @pruning.reload.quantity.to_i, "a shortfall"
    assert_one_figure("under the estimate")
    as_business(@business) { TimeTracking.edit!(entry, by: @owner, started_at: at("08:00"), stopped_at: at("14:00"), line: @pruning) }
    assert_one_figure("over again")

    invoice = bill!
    error = assert_raises(TimeTracking::Refused) { add(@riley, "09:00", "10:00") }
    assert_match "billed on #{invoice.number}", error.message
    assert_raises(TimeTracking::Refused) { as_business(@business) { TimeTracking.remove!(entry, by: @owner) } }
    assert_equal 0, assert_one_figure("billed").still_expected

    as_business(@business) { invoice.reload.void!(reason: "Wrong hours", by: @owner) }
    add(@riley, "09:00", "10:00")
    assert_equal 2, as_business(@business) { JobLineItem.find_by!(extra_hours_for_id: @pruning.id).quantity.to_i }
    assert_one_figure("voided and changed")
    bill!
    assert_equal 0, assert_one_figure("billed again").still_expected
  end

  test "cap with the quote's free hours: done takes them; billing ends at $0" do
    setup_job(hours: 3, quote_hours: 5)
    add(@marcus, "08:00", "12:00")
    complete!
    assert_equal 4, as_business(@business) { @pruning.reload.quantity.to_i }
    assert_nil as_business(@business) { @quote.reload.waiting_change_order }
    assert_one_figure("free hours taken")
    add(@riley, "08:00", "08:30")
    assert_equal "4.5".to_d, as_business(@business) { @pruning.reload.quantity }
    as_business(@business) { TimeEntry.find_by!(user: @riley).then { TimeTracking.remove!(_1, by: @owner) } }
    assert_equal 4, as_business(@business) { @pruning.reload.quantity.to_i }, "what completion took past the booking is free again"
    invoice = bill!
    assert_equal 88_00, assert_one_figure("billed").still_expected, "the quote's hour still to do"
    as_business(@business) { invoice.reload.void!(reason: "Wrong hours", by: @owner) }
    add(@riley, "08:00", "08:30")
    assert_one_figure("voided and changed")
    bill!
    assert_equal 44_00, assert_one_figure("billed again").still_expected, "half an hour still to do"
  end

  test "reopening drops the Extra hours line; completing again makes it again" do
    setup_job
    as_business(@business) { @business.update!(time_over_estimate: "bill_actual") }
    add(@marcus, "08:00", "14:00")
    complete!
    as_business(@business) { @job.reload.reopen! }
    assert_not as_business(@business) { JobLineItem.exists?(extra_hours_for_id: @pruning.id) }
    assert_equal 5, @pruning.reload.quantity.to_i
    complete!
    assert as_business(@business) { JobLineItem.exists?(extra_hours_for_id: @pruning.id) }
  end

  test "a completed line keeps the setting it was completed under" do
    setup_job
    add(@marcus, "08:00", "14:00")
    complete!
    as_business(@business) { @business.update!(time_over_estimate: "bill_actual") }
    add(@riley, "08:00", "09:00")
    assert_not as_business(@business) { JobLineItem.exists?(extra_hours_for_id: @pruning.id) }, "still capped"
  end

  test "cancelled jobs' time can't change; time on another job's visit is refused" do
    setup_job
    as_business(@business) { @job.reload.cancel!(by: @owner, notify_client: false) }
    assert_raises(TimeTracking::Refused) { add(@marcus, "09:00", "10:00") }
  end

  test "completing a visit stops everyone's timer on it" do
    setup_job
    travel_to at("09:00", day: 1) do
      as_business(@business) { @visit.reload.start!(by: @marcus) && TimeTracking.start!(@visit.reload, user: @marcus) && TimeTracking.start!(@visit.reload, user: @riley) }
    end
    travel_to(at("11:00", day: 1)) { as_business(@business) { @visit.reload.complete!(by: @marcus) } }
    assert_equal 0, as_business(@business) { TimeEntry.running.count }
    assert_equal 4, logged
  end

  test "a line with no quote line (a job from scratch, or a recurring quote's occurrence): capped at what it booked, or extra hours" do
    as_business(@business) { @business.update!(time_over_estimate: "bill_actual") }
    setup_job
    as_business(@business) do # an occurrence-like job: its own hourly line, no claim
      @job = Job.create!(client: @quote.client, property: @quote.client.properties.first, title: "Weekly pruning")
      @pruning = @job.line_items.create!(name: "Pruning", quantity: 2, unit: "hour", unit_price: "80")
      @visit = @job.visits.new(scheduled_on: @business.today, timing: "anytime", assignee_ids: [ @marcus.id ]).tap { _1.schedule!(by: @owner) }
    end
    add(@marcus, "08:00", "11:00")
    complete!
    assert_equal [ 2, 1 ], [ @pruning.reload.quantity.to_i, as_business(@business) { JobLineItem.find_by!(extra_hours_for_id: @pruning.id).quantity.to_i } ]
    as_business(@business) { @job.reload.reopen!; @business.update!(time_over_estimate: "cap") }
    complete!
    assert_equal [ 2, false ], [ @pruning.reload.quantity.to_i, as_business(@business) { JobLineItem.exists?(extra_hours_for_id: @pruning.id) } ], "no change order to go to"
  end

  test "R1 cap: the overrun change order holds exactly the hours over, lowered and deleted with the time; a sent one refuses a change" do
    setup_job(hours: 5)
    entry = add(@marcus, "08:00", "15:00") # 7 h
    assert_equal [ "Pruning: 5 to 7" ], summary, "drafted while the job is open"
    edit(entry, "14:00")
    assert_equal [ "Pruning: 5 to 6" ], summary, "lowered with the time"
    edit(entry, "15:00")
    complete!
    assert_equal [ "Pruning: 5 to 7" ], summary
    edit(entry, "13:00") # 5 h: nothing over
    assert_nil waiting, "the draft is deleted"
    edit(entry, "14:00")
    assert_equal [ "Pruning: 5 to 6" ], summary
    assert_one_figure("over again")
    as_business(@business) { waiting.mark_sent!(by: @owner, channel: "link") }
    error = assert_raises(TimeTracking::Refused) { edit(entry, "13:30") }
    assert_match "Withdraw it first", error.message
    approve!(waiting)
    assert_equal 6, as_business(@business) { @pruning.reload.quantity.to_i }, "the client approved what was tracked"
    assert_equal 6, logged
    assert_equal 0, assert_one_figure("approved").changes
  end

  test "R2 typed hours: refused on a line with tracked time; typed before don't count" do
    setup_job(hours: 5)
    as_business(@business) { @job.reload.log_work!(user: @marcus, by: @marcus, visit: @visit, totals: { @pruning.id => "3" }) } # before it had time
    add(@marcus, "08:00", "11:00")
    error = assert_raises(QuoteWork::Refused) { as_business(@business) { @job.reload.log_work!(user: @marcus, by: @marcus, visit: @visit, totals: { @pruning.id => "4" }) } }
    assert_match "takes its hours from tracked time", error.message
    assert_equal({ @pruning.id => [ [ @marcus, 3 ] ] }, as_business(@business) { @job.reload.work_by_person.slice(@pruning.id).transform_values { |list| list.map { [ _1, _2.to_i ] } } })
    complete!
    assert_equal 3, as_business(@business) { @pruning.reload.quantity.to_i }, "the 3 tracked hours, not 6"
    assert_nil waiting
    assert_one_figure("typed and tracked")
  end

  test "R3 the lock covers overrun work billed apart on the job's own invoice" do
    setup_job(hours: 5)
    entry = add(@marcus, "08:00", "15:00")
    complete!
    main = bill!
    approve!(waiting)
    apart = as_business(@business) { Invoice.where(job_id: @job.id).where.not(id: main.id).sole }
    as_business(@business) { main.reload.void!(reason: "fix", by: @owner) }
    error = assert_raises(TimeTracking::Refused) { edit(entry, "13:00") }
    assert_match "billed on #{apart.number}", error.message
    assert_includes as_business(@business) { TimeTracking.locked_line_ids(@job.reload) }, @pruning.id
  end

  test "R4 bill actual: the figures after a reopen and completing again" do
    setup_job(hours: 5)
    as_business(@business) { @business.update!(time_over_estimate: "bill_actual") }
    add(@marcus, "08:00", "15:00")
    complete!
    assert_one_figure("completed")
    as_business(@business) { @job.reload.reopen! }
    assert_one_figure("reopened")
    add(@riley, "08:00", "09:00")
    complete!
    assert_equal 3, as_business(@business) { JobLineItem.find_by!(extra_hours_for_id: @pruning.id).quantity.to_i }
    bill!
    assert_equal 0, assert_one_figure("billed").still_expected
  end

  test "R5 a phone clock that's off doesn't move the start; only a start that waited is backdated" do
    setup_job
    travel_to(at("09:00", day: 1)) do
      as_business(@business) { TimeTracking.start!(@visit, user: @marcus, at: (Time.current - 3.hours).iso8601, sent: (Time.current - 3.hours + 2.seconds).iso8601) }
    end
    travel_to(at("10:00", day: 1)) { as_business(@business) { TimeTracking.stop!(TimeEntry.running.sole, by: @marcus) } }
    assert_equal 1, logged
    assert_not as_business(@business) { TimeEntry.sole.offline }
    travel_to(at("12:00", day: 1)) do # a day's wait is capped at 24 hours
      as_business(@business) { TimeTracking.start!(@visit, user: @riley, at: (Time.current - 30.hours).iso8601, sent: Time.current.iso8601) }
      assert_equal Time.current - 24.hours, as_business(@business) { TimeEntry.running.sole.started_at }
    end
  end

  test "R6 rounding is per hourly item: 8 minutes on each of two items is a quarter hour each" do
    setup_job
    mulch = as_business(@business) { @job.reload.line_items.create!(name: "Mulching", quantity: 2, unit: "hour", unit_price: "60") }
    add(@marcus, "08:00", "08:08", line: @pruning)
    add(@marcus, "09:00", "09:08", line: mulch)
    assert_equal [ "0.25".to_d, "0.25".to_d ], [ logged, logged(mulch) ]
  end

  test "a sent overrun change order never stops a timer stopping, by hand or at 12 hours; the rest is offered once it's answered" do
    setup_job(hours: 5)
    add(@marcus, "08:00", "14:00") # 6 h: 1 over
    as_business(@business) { waiting.mark_sent!(by: @owner, channel: "link") }
    travel_to(at("09:00", day: 1)) { as_business(@business) { TimeTracking.start!(@visit.reload, user: @riley) } }
    travel_to(at("10:00", day: 1)) { as_business(@business) { TimeTracking.stop!(TimeEntry.running.sole, by: @riley) } }
    assert_equal 7, logged, "stopped, though the change order offers 1 hour"
    assert_equal [ "Pruning: 5 to 6" ], summary, "the sent change order is left as it is"
    travel_to(at("08:00", day: 1)) { as_business(@business) { TimeTracking.start!(@visit.reload, user: @marcus) } }
    travel_to(at("20:30", day: 1)) { as_business(@business) { TimersDueJob.run_for(@business) } }
    assert_equal 0, as_business(@business) { TimeEntry.running.count }, "the 12-hour stop isn't held up"
    assert_equal 19, logged
    assert_one_figure("stopped with a sent change order")
    approve!(waiting)
    assert_nil waiting
    as_business(@business) { QuoteChangeOrder.draft_work_done!(@job.reload, by: @owner) } # the job page's "Ask the client", or completing
    assert_equal [ "Pruning: 6 to 19" ], summary, "the rest is offered once it's answered"
    assert_one_figure("the rest offered")
    error = assert_raises(TimeTracking::Refused) { as_business(@business) { waiting.mark_sent!(by: @owner, channel: "link") } && add(@riley, "15:00", "16:00") }
    assert_match "Withdraw it first", error.message, "typed time still waits for it"
  end

  test "deactivating a member stops the timer they left running (#583)" do
    setup_job
    travel_to at("09:00", day: 1) do
      as_business(@business) { TimeTracking.start!(@visit, user: @marcus) }
      travel 90.minutes
      membership = as_business(@business) { BusinessUser.find_by!(user: @marcus) }
      membership.deactivate!(by: @owner)
      as_business(@business) do
        entry = TimeEntry.find_by!(user: @marcus)
        assert_equal at("10:30", day: 1), entry.stopped_at, "stopped when they left, not at the 12-hour limit"
        assert_equal [ "stopped", @owner.id ], entry.changes_made.order(:id).last.then { [ _1.action, _1.user_id ] }
      end
    end
  end
end
