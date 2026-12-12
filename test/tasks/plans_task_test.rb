require "test_helper"
require "rake"

# BIL-01: the operators' plan commands (until the operator console).
class PlansTaskTest < ActiveSupport::TestCase
  KEYS = %w[PLAN LIMIT FEATURE FIELD VALUE BUSINESS CLEAR SIZE APP_ENVIRONMENT].freeze

  setup { Rails.application.load_tasks unless Rake::Task.task_defined?("plans:set") }
  teardown { KEYS.each { ENV.delete(_1) } }

  def run_task(name, **env)
    KEYS.each { ENV.delete(_1) }
    env.each { ENV[_1.to_s.upcase] = _2 }
    Rake::Task[name].reenable
    capture_io { Rake::Task[name].invoke }
  end

  test "set changes limits, features, prices and visibility; a missing or bad value changes nothing" do
    run_task("plans:set", plan: "free", limit: "clients_served", value: "10")
    assert_equal 10, plans(:free).reload.limits["clients_served"]
    run_task("plans:set", plan: "free", limit: "clients_served", value: "unlimited")
    assert_nil plans(:free).reload.limits["clients_served"]
    run_task("plans:set", plan: "pro", field: "monthly_price", value: "54")
    assert_equal 5_400, plans(:pro).reload.monthly_price_cents
    assert_raises(SystemExit) { run_task("plans:set", plan: "free", limit: "team_members") }
    assert_equal 2, plans(:free).reload.limits["team_members"]
    assert_raises(SystemExit) { run_task("plans:set", plan: "pro", field: "public", value: "nope") }
    assert_raises(ActiveRecord::RecordInvalid) { run_task("plans:set", plan: "pro", feature: "sms", value: "yes") }
  end

  test "comp overrides one business, and refuses values that would break its pages" do
    business = businesses(:one)
    run_task("plans:comp", business: business.uid, limit: "clients_served", value: "50")
    assert_equal 50, business.reload.entitlements.limit(:clients_served)
    assert_raises(ActiveRecord::RecordInvalid) { run_task("plans:comp", business: business.uid, limit: "team_members", value: "ten") }
    run_task("plans:comp", business: business.uid, limit: "clients_served", clear: "1")
    assert_equal 10, business.reload.entitlements.limit(:clients_served)
  end

  test "over_team lists the businesses on a plan with more people than a smaller size would allow (#615)" do
    business = businesses(:one)
    business.update!(plan: plans(:pro))
    as_business(business) { 2.times { |i| Invitation.create!(email: "crew#{i}@example.com", role: "technician", invited_by: users(:one)) } }
    out, = run_task("plans:over_team", plan: "pro", size: "2")
    assert_match "1 business on Pro with more than 2 people", out
    assert_match "#{business.uid}  #{business.name}  3 people", out
    out, = run_task("plans:over_team", plan: "pro", size: "5")
    assert_match "0 businesses on Pro with more than 5 people", out
  end

  # Owner, 2026-12-12: staging's plans match the seed after every deploy; production keeps edits.
  test "db:prepare's sync re-applies the seed on staging only" do
    seeded = YAML.safe_load_file(Plan::SOURCE)
    plans(:pro).update!(limits: plans(:pro).limits.merge("team_members" => 10))

    run_task("plans:prepare_sync", app_environment: "production")
    assert_equal 10, plans(:pro).reload.limits["team_members"], "production keeps an operator's edit"

    run_task("plans:prepare_sync", app_environment: "staging")
    assert_equal seeded.dig("pro", "limits"), plans(:pro).reload.limits
    assert_equal seeded.dig("free", "limits"), plans(:free).reload.limits
  end
end
