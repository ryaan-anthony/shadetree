require "test_helper"

# #617: the trial's tips emails: day 1 (only before a first client is served) and mid-trial, each
# once, from 9 am in the business's time zone; never after subscribing, to an Owner who stopped
# them, or long after they were due.
class Billing::TrialTipsTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    Rails.configuration.x.billing.then { @before = [ _1.trial_days, _1.trial_plan ] }
    ENV["PLATFORM_POSTAL_ADDRESS"] = "1 Example Way, Austin, TX 78701"
  end

  teardown do
    Rails.configuration.x.billing.then { _1.trial_days, _1.trial_plan = @before }
    ENV.delete("PLATFORM_POSTAL_ADDRESS")
  end

  # A business set up at noon Pacific on Monday, November 2, 2026, with a `days`-day Pro trial.
  def new_business(timezone: "America/Los_Angeles", days: 14, at: Time.utc(2026, 11, 2, 20))
    Rails.configuration.x.billing.then { _1.trial_days, _1.trial_plan = days, "pro" }
    travel_to(at) { Business.create!(owner: users(:one), name: "Fresh Cuts", industry: "landscaping", timezone:) }
  end

  def checks_at(time) = travel_to(time) { BillingChecksJob.perform_now }
  def serve_a_client(business) = Tenancy.with_business(business) do
    client = Client.create!(display_name: "Dana", contact_methods_attributes: [ { kind: "phone", value: "5125550100" } ])
    UsageEvent.record!("quote_sent", Quote.start(client:), client:)
  end

  test "day 1's tip goes at 9 am the next day in the business's time zone, once, and schedules the next check" do
    business = new_business
    due = Time.utc(2026, 11, 3, 17) # 9 am PST
    assert_equal due, Billing::TrialTips.due_at(business, "first_steps")
    assert_equal due, business.billing_check_at

    assert_no_enqueued_emails { checks_at(due - 1.minute) }
    assert_enqueued_email_with BillingMailer, :trial_first_steps, params: { business:, user: users(:one) } do
      checks_at(due + 1.minute)
    end
    assert_equal [ "first_steps" ], business.reload.trial_tips_sent
    assert_equal Time.utc(2026, 11, 9, 17), business.billing_check_at # then day 7's
    assert_no_enqueued_emails { checks_at(due + 2.hours) }
  end

  test "9 am is the business's own: Auckland's comes the evening before in UTC" do
    business = new_business(timezone: "Pacific/Auckland", at: Time.utc(2026, 11, 2, 20)) # 9 am, Tuesday November 3 there
    assert_equal Time.utc(2026, 11, 3, 20), Billing::TrialTips.due_at(business, "first_steps") # 9 am NZDT on November 4
    assert_equal Time.utc(2026, 11, 9, 20), Billing::TrialTips.due_at(business, "midway")
  end

  test "day 1's tip is skipped once a client has been served, and isn't tried again" do
    business = new_business
    serve_a_client(business)
    assert_no_enqueued_emails { checks_at(Time.utc(2026, 11, 3, 17, 5)) }
    assert_equal [ "first_steps" ], business.reload.trial_tips_sent
  end

  test "the mid-trial tip goes on day 7 at 9 am, whatever was served" do
    business = new_business
    serve_a_client(business)
    checks_at(Time.utc(2026, 11, 3, 17, 5))
    assert_enqueued_email_with BillingMailer, :trial_midway, params: { business:, user: users(:one) } do
      checks_at(Time.utc(2026, 11, 9, 17, 5))
    end
    assert_equal Billing::TrialReminders.due_at(business.reload, 3), business.billing_check_at
  end

  test "a short trial leaves out the mid-trial tip when it would come with or after the 3-day reminder" do
    business = new_business(days: 9) # 3 days before the end is day 6
    checks_at(Time.utc(2026, 11, 3, 17, 5))
    assert_enqueued_email_with BillingMailer, :trial_ending, params: { business:, user: users(:one), days_left: 3 } do # the 3-day reminder, alone
      assert_enqueued_emails(1) { checks_at(Time.utc(2026, 11, 9, 17, 5)) }
    end
    assert_includes business.reload.trial_tips_sent, "midway"
  end

  test "nothing after subscribing, or when comped" do
    business = new_business
    business.update_columns(billing_status: "active")
    assert_no_enqueued_emails { Billing::TrialTips.send_due!(business, at: Time.utc(2026, 11, 3, 17, 5)) }
    business.update_columns(billing_status: "comped")
    assert_no_enqueued_emails { Billing::TrialTips.send_due!(business, at: Time.utc(2026, 11, 9, 17, 5)) }
    assert_empty business.reload.trial_tips_sent
  end

  test "a tip more than a day late is marked done without sending (an operator's trial for an older business)" do
    business = new_business
    assert_no_enqueued_emails { checks_at(Time.utc(2026, 11, 4, 18)) }
    assert_equal [ "first_steps" ], business.reload.trial_tips_sent
  end

  test "an Owner who stopped tips gets none; another Owner still does" do
    business = new_business
    users(:one).update!(trial_tips_off: true)
    assert_no_enqueued_emails { checks_at(Time.utc(2026, 11, 3, 17, 5)) }

    business.add_user(users(:two), role: "owner")
    assert_enqueued_email_with BillingMailer, :trial_midway, params: { business:, user: users(:two) } do
      checks_at(Time.utc(2026, 11, 9, 17, 5))
    end
  end

  test "without the platform's postal address (required in marketing email) no tip is sent, and it's logged" do
    ENV.delete("PLATFORM_POSTAL_ADDRESS")
    business = new_business
    assert_no_enqueued_emails { checks_at(Time.utc(2026, 11, 3, 17, 5)) }
    assert_equal [ "first_steps" ], business.reload.trial_tips_sent
    assert_enqueued_emails(1) { checks_at(Billing::TrialReminders.due_at(business, 3) + 1.minute) } # account emails still go
  end
end
