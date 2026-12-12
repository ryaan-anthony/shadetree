require "test_helper"

# #616, #637 review: the trial banner, shown on every page in a trial's last days, counts no
# usage: its summary needs only the plans. The full list (emails, Settings → Plan) counts once.
class BillingHelperTest < ActionView::TestCase
  setup do
    @business = businesses(:one)
    @business.update_columns(trial_plan_id: plans(:pro).id, plan_id: plans(:pro).id, trial_ends_at: 2.days.from_now, billing_status: "trialing")
    @business.reload.trial_plan
    free_plan
  end

  def queries(&)
    sql = []
    callback = ->(*, payload) { sql << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:cached] }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &)
    sql
  end

  test "the banner's summary runs no queries once the plans are loaded" do
    summary = nil
    assert_empty queries { summary = plan_change_summary(trial_changes(@business, usage: false)) }
    assert_match "On Free: 10 clients a month, 2 people, and 1 GB of photos and attachments.", summary
    assert_nil trial_changes(@business, usage: false).limit_for(:team_members).used
  end

  test "the full list counts usage, once a request" do
    assert_not_empty queries { plan_change_lines(trial_changes(@business)) }
    assert_empty queries { plan_change_lines(trial_changes(@business)) }, "memoized"
    assert_equal 1, trial_changes(@business).limit_for(:team_members).used
  end
end
