require "test_helper"

# #617: "Need more time? Add 7 days": offered on Settings → Plan and through the 3-day email's
# link, which opens a confirm page (nothing on GET); the POST extends once, for Owners only.
class Admin::TrialExtensionTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one)
    travel_to Time.utc(2026, 11, 10, 15)
    @business.update_columns(trial_plan_id: plans(:pro).id, plan_id: plans(:pro).id, billing_status: "trialing", trial_ends_at: Time.utc(2026, 11, 13, 20))
    sign_in users(:one)
    post switch_admin_business_path, params: { business: @business.uid }
  end

  def serve_a_client(business = @business) = as_business(business) do
    client = Client.create!(display_name: "Dana", contact_methods_attributes: [ { kind: "phone", value: "5125550100" } ])
    UsageEvent.record!("invoice_sent", client, client:)
  end

  # The "Trial Extended" events sent to analytics (MKT-04) while the block runs.
  def tracked(&)
    env = { "ANALYTICS_HOST" => "https://stats.example.com", "ANALYTICS_DOMAIN" => "getshadetree.com" }
    env.each { ENV[_1] = _2 }
    Rails.configuration.x.analytics = true
    before = enqueued_jobs.size
    yield
    enqueued_jobs.drop(before).select { _1["job_class"] == "AnalyticsEventJob" }.map { _1["arguments"].first(2) }
  ensure
    env.each_key { ENV.delete(_1) }
    Rails.configuration.x.analytics = false
  end

  test "the plan page offers it once a client is served; the confirm page changes nothing; Add 7 days does, once" do
    get admin_plan_path
    assert_select "#trial-extension-offer", 0
    serve_a_client
    get admin_plan_path
    assert_select "#trial-extension-offer a[href='#{admin_trial_extension_path}']", "Add 7 days"

    get admin_trial_extension_path
    assert_response :success
    assert_select "#extension-impact", /ends on Nov 13, 2026; with 7 more days it ends on Nov 20, 2026/
    assert_select "form[action='#{admin_trial_extension_path}'][method=post] input[type=submit][value='Add 7 days']"
    assert_nil @business.reload.trial_extended_at, "a GET changes nothing"

    events = tracked { post admin_trial_extension_path }
    assert_redirected_to admin_plan_path
    assert_equal "Done. Your Pro trial now ends on November 20, 2026.", flash[:notice]
    assert_equal [ [ "Trial Extended", "https://getshadetree.com/app/trial-extended" ] ], events
    assert_equal Time.utc(2026, 11, 20, 20), @business.reload.trial_ends_at

    follow_redirect!
    assert_select "#trial-extended", /You added 7 days to this trial/
    assert_select "#trial-extension-offer", 0

    events = tracked { post admin_trial_extension_path }
    assert_empty events
    assert_redirected_to admin_trial_extension_path
    assert_match "already added 7 days", flash[:alert]
    assert_equal Time.utc(2026, 11, 20, 20), @business.reload.trial_ends_at
    get admin_trial_extension_path
    assert_select "#extension-refused", /already added 7 days/
  end

  test "before a first client the confirm page says why, and the POST does nothing" do
    get admin_trial_extension_path
    assert_select "#extension-refused", /once you've served your first client/
    post admin_trial_extension_path
    assert_nil @business.reload.trial_extended_at
  end

  test "the email's link opens it for the business it's about, never one the person isn't in" do
    serve_a_client
    businesses(:two).update_columns(trial_plan_id: plans(:pro).id, plan_id: plans(:pro).id, billing_status: "trialing", trial_ends_at: 5.days.from_now)
    business_users(:one_member_of_two).update!(role: "owner")
    serve_a_client(businesses(:two))

    get admin_trial_extension_path(business: businesses(:two).uid)
    assert_select "#extension-impact", /for #{businesses(:two).name}/
    post admin_trial_extension_path
    assert businesses(:two).reload.trial_extended_at
    assert_nil @business.reload.trial_extended_at

    business_users(:one_member_of_two).destroy!
    get admin_trial_extension_path(business: businesses(:two).uid)
    assert_select "#extension-impact", /for #{@business.name}/, "not a member of two any more: stays on their own business"
  end

  test "Admins can't extend" do
    serve_a_client
    @business.business_users.create!(user: users(:two), role: "owner", active: true)
    @business.business_users.find_by(user: users(:one)).update!(role: "admin")
    get admin_trial_extension_path
    assert_not_equal 200, response.status
    post admin_trial_extension_path
    assert_nil @business.reload.trial_extended_at
  end

  test "operators see it in the billing history, apart from their own trial changes" do
    serve_a_client
    post admin_trial_extension_path
    sign_in_operator
    get ops_business_path(@business)
    assert_select "#billing-history li", /Trial extended by the owner.*Pro, 7 more days, until 2026-11-20/m
  end
end
