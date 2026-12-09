require "test_helper"

# BIL-07 (#626): signing in keeps a business that was going to be closed for inactivity, the
# notice's links open the right business, Owners see a banner while it's scheduled, and
# operators list, postpone and call off closures, each audited.
class InactiveClosuresTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    @business = businesses(:one)
    @business.update_columns(inactivity_notice_at: 1.day.ago, inactivity_closes_at: 29.days.from_now, created_at: 8.months.ago)
    BusinessUser.where(business: @business).update_all(last_active_at: 7.months.ago)
  end

  test "a member opening the business keeps it open, says so, and emails the Owners" do
    sign_in users(:one)
    assert_enqueued_email_with InactiveClosureMailer, :kept, params: { business: @business, user: users(:one), closes_on: nil } do
      get admin_root_path
    end
    assert_response :success
    assert_match "Test Business One stays open", response.body
    assert_select "#inactivity-banner", 0
    @business.reload
    assert_nil @business.inactivity_closes_at
    entry = AuditEntry.find_by!(action: "business.inactive_closure_kept")
    assert_equal [ "system", users(:one) ], [ entry.operator_email, entry.target_user ]
    assert_no_enqueued_emails { get admin_root_path }
  end

  test "a technician using it keeps it too" do
    two = businesses(:two)
    two.update_columns(inactivity_notice_at: 1.day.ago, inactivity_closes_at: 29.days.from_now)
    sign_in users(:one) # Owner of one, technician in two
    post switch_admin_business_path, params: { business: two.uid }
    assert_nil two.reload.inactivity_closes_at
  end

  test "Owners see a banner while it's scheduled (as when support views as the Owner)" do
    two = businesses(:two)
    two.update_columns(inactivity_notice_at: 1.day.ago, inactivity_closes_at: 29.days.from_now)
    sign_in_operator
    post ops_business_impersonation_path(two), params: { member: business_users(:two).uid, reason: "Ticket: closing date" }
    get admin_root_path
    assert two.reload.inactivity_closes_at, "viewing as a member isn't activity"
    assert_select "#inactivity-banner", /Test Business Two will be closed on .* nobody has used it for 6 months/m
    assert_select "#inactivity-banner a[href=?]", admin_data_exports_path
  end

  test "the notice's links open that business (switching to it first), or Your data" do
    sign_in users(:one)
    @business.update_columns(inactivity_notice_at: nil, inactivity_closes_at: nil)
    get admin_open_business_path(@business.uid)
    assert_redirected_to admin_root_path
    get admin_open_business_path(@business.uid, to: "data")
    assert_redirected_to admin_data_exports_path

    two = businesses(:two)
    get admin_open_business_path(two.uid, to: "data")
    assert_response :success
    assert_select "#open-business", /Open Test Business Two/
    post switch_admin_business_path, params: { business: two.uid, to: "data" }
    assert_redirected_to admin_data_exports_path
  end

  test "the link to a business you're not in is not found" do
    sign_in users(:two)
    assert_not_found_across_businesses { get admin_open_business_path(@business.uid) }
  end

  test "operators see scheduled closures, postpone them by 30 days and call them off, with a reason and a fresh code" do
    closes_at = @business.inactivity_closes_at
    sign_in_operator(users(:two))
    get ops_inactive_closures_path
    assert_select "#closure-#{@business.uid}", /Test Business One.*Closes/m
    get ops_business_path(@business)
    assert_select "body", /Closing: inactive/

    patch ops_inactive_closure_path(@business.uid), params: { reason: " " }
    assert_equal "Give a reason.", flash[:alert]

    @business.update_columns(inactivity_reminded_days: 7)
    patch ops_inactive_closure_path(@business.uid), params: { reason: "Owner asked for more time" }
    @business.reload
    assert_equal closes_at + 30.days, @business.inactivity_closes_at
    assert_nil @business.inactivity_reminded_days
    entry = AuditEntry.find_by!(action: "business.inactive_closure_postponed")
    assert_equal [ users(:two), "Owner asked for more time", InactiveClosure.closes_on(@business).iso8601 ], [ entry.operator_user, entry.reason, entry.data["closes_on"] ]

    assert_enqueued_email_with InactiveClosureMailer, :kept, params: { business: @business, user: users(:one), closes_on: nil } do
      delete ops_inactive_closure_path(@business.uid), params: { reason: "Seasonal business, back in spring" }
    end
    assert_nil @business.reload.inactivity_closes_at
    assert AuditEntry.exists?(action: "business.inactive_closure_cancelled", reason: "Seasonal business, back in spring", operator_user: users(:two))
    delete ops_inactive_closure_path(@business.uid), params: { reason: "again" }
    assert_match "isn't due to be closed", flash[:alert]

    travel 6.minutes do
      patch ops_inactive_closure_path(@business.uid), params: { reason: "x" }
      assert_redirected_to new_ops_two_factor_verification_path(recent: 1)
    end
  end

  test "the console list is for operators only" do
    sign_in users(:one)
    get ops_inactive_closures_path
    assert_response :not_found
  end
end
