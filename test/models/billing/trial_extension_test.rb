require "test_helper"

# #617: the one self-serve 7-day trial extension: only while trialing, open, and after a first
# client served; once per business; it reschedules the reminders and is in the billing history.
class Billing::TrialExtensionTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one)
    travel_to Time.utc(2026, 11, 10, 15)
    @business.update_columns(trial_plan_id: plans(:pro).id, plan_id: plans(:pro).id, billing_status: "trialing", trial_ends_at: Time.utc(2026, 11, 13, 20), trial_reminded_days: 3)
  end

  def serve_a_client = Tenancy.with_business(@business) do
    client = Client.create!(display_name: "Dana", contact_methods_attributes: [ { kind: "phone", value: "5125550100" } ])
    UsageEvent.record!("visit_scheduled", client, client:)
  end

  def history = Tenancy.with_business(@business) { BillingEvent.recent.map { [ _1.label, _1.summary ] } }

  test "offered only once a client has been served (a quote, a visit or an invoice), ever" do
    assert_equal :no_client_served, Billing::TrialExtension.refusal(@business)
    assert_not Billing::TrialExtension.extend!(@business)
    serve_a_client
    assert Billing::TrialExtension.eligible?(@business)
  end

  test "adds 7 days once, resets the reminders, records it and works the plan out again" do
    serve_a_client
    assert Billing::TrialExtension.extend!(@business)
    @business.reload
    assert_equal Time.utc(2026, 11, 20, 20), @business.trial_ends_at
    assert_equal Time.current, @business.trial_extended_at
    assert_nil @business.trial_reminded_days
    assert_equal [ plans(:pro), "trialing" ], [ @business.plan, @business.billing_status ]
    assert_equal Billing::TrialReminders.due_at(@business, 3), @business.billing_check_at
    entries = history
    assert_equal [ "Trial extended by the owner", "Pro, 7 more days, until 2026-11-20" ], entries.first
    assert_not_includes entries.map(&:first), "Trial changed" # an operator's change is another kind

    assert_equal :taken, Billing::TrialExtension.refusal(@business)
    assert_not Billing::TrialExtension.extend!(@business)
    assert_equal Time.utc(2026, 11, 20, 20), @business.reload.trial_ends_at
    assert_equal 1, history.count { _1.first == "Trial extended by the owner" }
  end

  test "the 3-day and 1-day reminders come again before the new end" do
    serve_a_client
    Billing::TrialExtension.extend!(@business)
    three_days = Billing::TrialReminders.due_at(@business.reload, 3)
    assert_enqueued_email_with BillingMailer, :trial_ending, params: { business: @business, user: users(:one), days_left: 4 } do
      travel_to(three_days + 1.minute) { BillingChecksJob.perform_now }
    end
  end

  test "not after subscribing, once the trial is over, or for a closed or suspended business" do
    serve_a_client
    @business.update_columns(billing_status: "active")
    assert_equal :not_trialing, Billing::TrialExtension.refusal(@business)
    @business.update_columns(billing_status: "trialing", trial_ends_at: 1.minute.ago)
    assert_equal :not_trialing, Billing::TrialExtension.refusal(@business)
    @business.update_columns(trial_ends_at: 3.days.from_now, suspended_at: Time.current)
    assert_equal :closed, Billing::TrialExtension.refusal(@business)
    @business.update_columns(suspended_at: nil, active: false)
    assert_equal :closed, Billing::TrialExtension.refusal(@business)
    assert_not Billing::TrialExtension.extend!(@business)
  end
end
