require "test_helper"

# BIL-07 (#626): Free businesses nobody has used for 6 months get 30 days' notice, reminders 7
# days and 1 day before (at 9 am on their own clock), and are deleted on the date unless there's
# activity. The hourly job can run any number of times without sending or deleting twice.
class InactiveClosureTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one) # New York, owner users(:one)
    @start = Time.zone.parse("2026-01-10 15:00 UTC")
    @business.update_columns(created_at: @start)
    BusinessUser.where(business: @business).update_all(last_active_at: @start)
  end

  def run_at(time) = travel_to(time) { InactiveBusinessesJob.perform_now }
  def local(business, string) = business.time_zone.parse(string)
  def mails(kind) = enqueued_jobs.count { _1["arguments"][0..1] == [ "InactiveClosureMailer", kind.to_s ] }

  test "the notice goes out at 9 am business time once 6 months have passed; closing is 30 days later; reminders 7 and 1 day before, once each" do
    # 6 months after 2026-01-10 10:00 New York time is 2026-07-10 10:00, past 9 am: the notice waits for the next morning.
    assert_equal local(@business, "2026-07-11 09:00"), InactiveClosure.notice_due_at(@business)
    run_at(local(@business, "2026-07-11 08:59"))
    assert_nil @business.reload.inactivity_closes_at

    assert_enqueued_email_with InactiveClosureMailer, :notice, params: { business: @business, user: users(:one), closes_on: Date.new(2026, 8, 10) } do
      run_at(local(@business, "2026-07-11 09:05"))
    end
    @business.reload
    assert_equal local(@business, "2026-08-10 09:00"), @business.inactivity_closes_at
    assert AuditEntry.exists?(action: "business.inactive_closure_scheduled", business: @business, operator_email: "system")

    assert_no_enqueued_emails do
      run_at(local(@business, "2026-07-11 10:05")) # again: nothing new
      run_at(local(@business, "2026-08-03 08:59"))
    end
    assert_enqueued_email_with InactiveClosureMailer, :reminder, params: { business: @business, user: users(:one), closes_on: Date.new(2026, 8, 10) } do
      run_at(local(@business, "2026-08-03 09:00"))
    end
    assert_no_enqueued_emails { run_at(local(@business, "2026-08-04 09:00")) }
    assert_enqueued_emails(1) { run_at(local(@business, "2026-08-09 09:30")) }
    assert_no_enqueued_emails { run_at(local(@business, "2026-08-09 20:00")) }
    assert Business.exists?(@business.id)
  end

  test "times follow each business's own clock" do
    tokyo = businesses(:two)
    tokyo.update_columns(timezone: "Asia/Tokyo", created_at: @start) # 2026-01-11 00:00 in Tokyo
    BusinessUser.where(business: tokyo).update_all(last_active_at: nil)
    BusinessUser.where(user: users(:one), business: tokyo).delete_all
    assert_equal local(tokyo, "2026-07-11 09:00"), InactiveClosure.notice_due_at(tokyo)
    assert_equal Time.utc(2026, 7, 11, 0, 0), InactiveClosure.notice_due_at(tokyo).utc

    run_at(Time.utc(2026, 7, 11, 0, 30)) # 9:30 in Tokyo, 8:30 pm the day before in New York
    assert tokyo.reload.inactivity_closes_at
    assert_nil @business.reload.inactivity_closes_at
    assert_equal Date.new(2026, 8, 10), InactiveClosure.closes_on(tokyo)
    assert_equal Time.utc(2026, 8, 10, 0, 0), tokyo.inactivity_closes_at
    assert_equal Time.utc(2026, 8, 3, 0, 0), InactiveClosure.reminder_due_at(tokyo, 7)
  end

  test "a team member using the app, or a client's payment, is activity" do
    travel_to(@start + 5.months) { BusinessUser.where(business: @business).update_all(last_active_at: Time.current) }
    run_at(@start + 7.months)
    assert_nil @business.reload.inactivity_closes_at

    BusinessUser.where(business: @business).update_all(last_active_at: @start)
    travel_to(@start + 5.months) { pay_an_invoice }
    run_at(@start + 7.months)
    assert_nil @business.reload.inactivity_closes_at
    run_at(@start + 11.months + 1.day)
    assert @business.reload.inactivity_closes_at
  end

  test "only Free businesses that aren't trialing, comped, paying, suspended, held for a check or being deleted" do
    run_at(@start + 7.months) # the baseline: business one is due
    assert @business.reload.inactivity_closes_at
    @business.update_columns(inactivity_closes_at: nil, inactivity_notice_at: nil, inactivity_counted_from: nil)

    {
      billing_status: "trialing", suspended_at: Time.current, deletion_due_at: 1.week.from_now,
      send_review_requested_at: Time.current, plan_overrides: { "limits" => { "quotes_per_month" => nil } }, active: false
    }.each do |column, value|
      original = @business.public_send(column)
      @business.update_columns(column => value)
      assert_not InactiveClosure.eligible?(@business), column
      run_at(@start + 7.months)
      assert_nil @business.reload.inactivity_closes_at, column
      @business.update_columns(column => original)
    end
    @business.update_columns(billing_status: "comped", comp_plan_id: plans(:business).id, plan_id: plans(:business).id)
    assert_not InactiveClosure.eligible?(@business)
    @business.update_columns(billing_status: "active")
    assert_not InactiveClosure.eligible?(@business)
  end

  test "a business that moves to Free starts its 6 months from the move" do
    @business.update_columns(plan_id: plans(:business).id, billing_status: "trialing", trial_plan_id: plans(:business).id, trial_ends_at: @start + 3.months)
    travel_to(@start + 3.months + 1.hour) { @business.with_lock { Billing::PlanResolver.apply!(@business) } }
    assert_equal [ plans(:free), "free" ], [ @business.reload.plan, @business.billing_status ]
    assert_in_delta @start + 3.months + 1.hour, @business.inactivity_counted_from, 1

    @business.update_columns(trial_ends_at: nil) # only the move itself counts
    run_at(@start + 7.months)
    assert_nil @business.reload.inactivity_closes_at
    run_at(@start + 9.months + 2.days)
    assert @business.reload.inactivity_closes_at
  end

  test "a payment after the notice calls it off at the next check, and the Owners are told it stays open" do
    run_at(@start + 7.months)
    assert @business.reload.inactivity_closes_at
    travel_to(@start + 7.months + 1.day) { pay_an_invoice }
    assert_enqueued_email_with InactiveClosureMailer, :kept, params: { business: @business, user: users(:one), closes_on: nil } do
      run_at(@start + 7.months + 1.day + 1.hour)
    end
    @business.reload
    assert_equal [ nil, nil, nil ], [ @business.inactivity_closes_at, @business.inactivity_notice_at, @business.inactivity_reminded_days ]
    assert AuditEntry.exists?(action: "business.inactive_closure_kept", business: @business)
    assert_no_enqueued_emails { run_at(@start + 7.months + 2.days) } # the 6 months start again
  end

  test "keep! calls it off once; a business that stops being eligible is called off without the email" do
    run_at(@start + 7.months)
    travel_to(@start + 7.months + 1.day) do
      assert_enqueued_emails(1) { assert InactiveClosure.keep!(@business.reload, user: users(:one)) }
      assert_no_enqueued_emails { assert_not InactiveClosure.keep!(@business.reload, user: users(:one)) }
      assert_in_delta Time.current, @business.reload.inactivity_counted_from, 1
    end

    run_at(@start + 14.months)
    assert @business.reload.inactivity_closes_at
    @business.update_columns(suspended_at: Time.current, active: false)
    assert_no_enqueued_emails { run_at(@start + 14.months + 1.hour) }
    assert_nil @business.reload.inactivity_closes_at
    assert_equal "No longer a Free business that can be closed", AuditEntry.where(action: "business.inactive_closure_cancelled").last.reason
  end

  test "on the date the business and its data are deleted, every Owner gets a last email, and their accounts stay" do
    @business.add_user(users(:two), role: "owner")
    BusinessUser.where(business: @business).update_all(last_active_at: @start)
    run_at(@start + 7.months)
    closes_at = @business.reload.inactivity_closes_at
    assert_equal 2, mails(:notice)

    run_at(InactiveClosure.reminder_due_at(@business, 1) + 47.minutes)
    assert_equal 2, mails(:reminder)
    assert_equal closes_at, @business.reload.inactivity_closes_at, "on time: the date stays"
    clear_enqueued_jobs
    assert_enqueued_email_with InactiveClosureMailer, :closed, params: { email: "user1@example.com", first_name: "John", business_name: "Test Business One" } do
      run_at(closes_at + 1.minute)
    end
    assert_equal 2, mails(:closed)
    assert_not Business.exists?(@business.id)
    assert_equal 0, BusinessUser.where(business_id: @business.id).count
    assert User.exists?(users(:one).id)
    assert User.exists?(users(:two).id)
    entry = AuditEntry.find_by!(action: "business.closed_inactive")
    assert_equal "Test Business One", entry.data["business_name"]

    clear_enqueued_jobs
    run_at(closes_at + 2.hours) # nothing left to do
    assert_equal 0, mails(:closed)
  end

  test "the notice and reminder aren't sent if, by then, the closure was called off or moved" do
    run_at(@start + 7.months)
    closes_on = InactiveClosure.closes_on(@business.reload)
    travel_to(@start + 7.months + 1.day) { InactiveClosure.keep!(@business, user: users(:one)) }
    assert_nil InactiveClosureMailer.with(business: @business, user: users(:one), closes_on:).notice.message.to

    run_at(@start + 14.months)
    @business.reload
    mail = InactiveClosureMailer.with(business: @business, user: users(:one), closes_on: InactiveClosure.closes_on(@business)).notice
    assert_equal [ "user1@example.com" ], mail.to
    assert_match "Test Business One will be closed on", mail.subject
    body = mail.text_part.body.to_s
    assert_match "clients, quotes, jobs, invoices, payments, photos and files", body
    assert_match "/admin/open/#{@business.uid}", body
    assert_match "/admin/open/#{@business.uid}?to=data", body
  end

  test "a check that didn't run over the date: the last reminder goes first, and the date moves a full day on" do
    run_at(local(@business, "2026-07-11 09:05"))
    closes_at = @business.reload.inactivity_closes_at
    assert_equal local(@business, "2026-08-10 09:00"), closes_at
    clear_enqueued_jobs
    back = closes_at + 10.days + 2.hours # the job was down from before the reminders until well after the date
    run_at(back)
    assert Business.exists?(@business.id), "never closed without the last reminder"
    assert_equal 1, mails(:reminder)
    @business.reload
    assert_equal [ 1, back ], [ @business.inactivity_reminded_days, @business.inactivity_reminded_at ]
    assert_equal local(@business, "2026-08-22 09:00"), @business.inactivity_closes_at # the first 9 am a full day after
    assert AuditEntry.exists?(action: "business.inactive_closure_postponed", operator_email: "system", business: @business)

    run_at(local(@business, "2026-08-21 09:30"))
    assert Business.exists?(@business.id)
    assert_equal 1, mails(:reminder)
    run_at(local(@business, "2026-08-22 09:10"))
    assert_not Business.exists?(@business.id)
  end

  test "a last reminder sent late on the day before moves the date; the reminder says when" do
    run_at(local(@business, "2026-07-11 09:05"))
    run_at(local(@business, "2026-08-03 09:47")) # 7 days
    run_at(local(@business, "2026-08-09 20:00")) # the morning's runs were missed
    assert_equal local(@business, "2026-08-11 09:00"), @business.reload.inactivity_closes_at
    run_at(local(@business, "2026-08-10 10:00"))
    assert Business.exists?(@business.id)

    travel_to(local(@business, "2026-08-10 10:00")) do
      assert_match "2026, tomorrow, because", reminder_text(Date.new(2026, 8, 11))
    end
    travel_to(local(@business, "2026-08-09 20:00")) do
      assert_match "2026, in 2 days, because", reminder_text(Date.new(2026, 8, 11))
    end
    travel_to(local(@business, "2026-08-11 08:00")) do
      assert_match "2026, today, because", reminder_text(Date.new(2026, 8, 11))
    end
  end

  test "a step whose emails can't be queued isn't recorded, and is tried again at the next check" do
    failing_enqueue { run_at(local(@business, "2026-07-11 09:05")) }
    @business.reload
    assert_nil @business.inactivity_closes_at
    assert_not AuditEntry.exists?(action: "business.inactive_closure_scheduled")

    run_at(local(@business, "2026-07-11 10:05"))
    assert_equal local(@business, "2026-08-10 09:00"), @business.reload.inactivity_closes_at
    assert_equal 1, mails(:notice)

    failing_enqueue { run_at(local(@business, "2026-08-03 09:30")) }
    assert_nil @business.reload.inactivity_reminded_days
    run_at(local(@business, "2026-08-03 10:30"))
    assert_equal 7, @business.reload.inactivity_reminded_days
  end

  test "a closing that started but didn't finish: no one can keep it then, the next check finishes it, unless there was activity" do
    run_at(local(@business, "2026-07-11 09:05"))
    @business.reload.update_columns(inactivity_closing_at: Time.current, inactivity_reminded_days: 1, inactivity_reminded_at: 1.week.ago)
    assert_not InactiveClosure.keep!(@business, user: users(:one))
    assert_raises(InactiveClosure::NotScheduled) { InactiveClosure.cancel!(@business, operator: users(:two), reason: "x") }

    BusinessUser.where(business: @business).update_all(last_active_at: Time.current) # e.g. before the mark, seen at the last look
    assert_equal :kept, InactiveClosure.check!(@business)
    assert_nil @business.reload.inactivity_closing_at
    assert Business.exists?(@business.id)

    BusinessUser.where(business: @business).update_all(last_active_at: @start)
    @business.update_columns(inactivity_notice_at: 1.month.ago, inactivity_closes_at: 1.day.ago, inactivity_closing_at: 1.hour.ago,
                             inactivity_counted_from: nil, inactivity_reminded_days: 1, inactivity_reminded_at: 3.days.ago)
    assert_equal :closed, InactiveClosure.check!(@business)
    assert_not Business.exists?(@business.id)
  end

  test "an overlapping run that finds the business already closed does nothing" do
    stale = Business.find(@business.id)
    BusinessDeletion.run!(@business)
    assert_nil InactiveClosure.check!(stale)
    assert_not InactiveClosure.keep!(stale, user: users(:one))
  end

  private

  # The queue's database can't be reached: queueing an email raises.
  def failing_enqueue
    InactiveClosureMailer.define_singleton_method(:with) { |**| raise ActiveJob::EnqueueError, "queue database unavailable" }
    yield
  ensure
    InactiveClosureMailer.singleton_class.send(:remove_method, :with)
  end

  def reminder_text(closes_on)
    @business.reload.update_columns(inactivity_closes_at: @business.local_time(closes_on, "9:00"))
    InactiveClosureMailer.with(business: @business, user: users(:one), closes_on:).reminder.text_part.body.to_s
  end

  def pay_an_invoice
    as_business(@business) do
      client = Client.create!(display_name: "Pat Lee", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ],
                              properties_attributes: [ { address_line1: "4 Oak Rd", billing: true } ])
      invoice = Invoice.start(client:)
      invoice.sync_line_items([ { "key" => "a", "name" => "Work", "quantity" => "1", "unit_price" => "100" } ])
      invoice.update!(tax_rates: [])
      invoice.record_payment!(by: users(:one), amount: "100", received_on: @business.today, payment_method: "cash")
    end
  end
end
