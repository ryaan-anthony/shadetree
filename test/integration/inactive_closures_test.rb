require "test_helper"

# BIL-08 (#626): signing in keeps a business that was going to be closed for inactivity, the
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

  test "a sign-in that stops at new Terms to accept still keeps it" do
    sign_in users(:one)
    with_material_terms_update do
      @business.update_columns(inactivity_notice_at: 1.day.ago, inactivity_closes_at: 29.days.from_now)
      get admin_open_business_path(@business.uid)
      assert_redirected_to legal_acceptance_path
      assert_nil @business.reload.inactivity_closes_at
    end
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

  test "the link to a business you're not in, or one that's been closed, shows the same plain page" do
    sign_in users(:two)
    assert_not_found_across_businesses { get admin_open_business_path(@business.uid) }
    assert_select "#business-unavailable", /isn't available/
    get admin_open_business_path("closedBizUid1")
    assert_response :not_found
    assert_select "#business-unavailable", /isn't available/
  end

  test "operators see scheduled closures, postpone them by 30 days and call them off, with a reason and a fresh code" do
    sign_in_operator(users(:two))
    get ops_inactive_closures_path
    assert_select "#closure-#{@business.uid}", /Test Business One.*Closes/m
    get ops_business_path(@business)
    assert_select "body", /Closing: inactive/

    patch ops_inactive_closure_path(@business.uid), params: { reason: " " }
    assert_equal "Give a reason.", flash[:alert]

    closes_at = @business.local_time(Date.new(2027, 10, 25), "9:00") # New York's clocks go back on 2027-11-07
    @business.update_columns(inactivity_reminded_days: 7, inactivity_closes_at: closes_at)
    patch ops_inactive_closure_path(@business.uid), params: { reason: "Owner asked for more time" }
    @business.reload
    assert_equal @business.local_time(Date.new(2027, 11, 24), "9:00"), @business.inactivity_closes_at, "30 days on the business's clock: still 9 am"
    assert_equal 9, @business.inactivity_closes_at.in_time_zone(@business.time_zone).hour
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

    @business.update_columns(inactivity_notice_at: 1.day.ago, inactivity_closes_at: 29.days.from_now)
    InactiveClosure.keep!(@business, user: users(:one)) # someone signs in while the page is open
    patch ops_inactive_closure_path(@business.uid), params: { reason: "More time" }
    assert_equal "Test Business One isn't due to be closed any more.", flash[:alert]
    @business.update_columns(inactivity_notice_at: 1.day.ago, inactivity_closes_at: 1.hour.ago, inactivity_closing_at: Time.current)
    get ops_inactive_closures_path
    assert_select "#closure-#{@business.uid}", /Closing now/
    delete ops_inactive_closure_path(@business.uid), params: { reason: "Keep" }
    assert_equal "Test Business One is being closed now.", flash[:alert]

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

  private

  def with_material_terms_update
    original = LegalDocument::ALL
    updated = original.merge("terms" => LegalDocument.new("terms", "Terms of Service", "x", [
      LegalDocument::FIRST, { version: "2027-01-01", effective_on: Date.new(2027, 1, 1), summary: "New billing terms.", material: true }
    ])).freeze
    LegalDocument.send(:remove_const, :ALL)
    LegalDocument.const_set(:ALL, updated)
    users(:one).update_columns(terms_version: "2026-12-13") # fixtures have accepted the newest version, even one not in force yet
    travel_to(Date.new(2027, 1, 10)) { yield }
  ensure
    LegalDocument.send(:remove_const, :ALL)
    LegalDocument.const_set(:ALL, original)
  end
end
