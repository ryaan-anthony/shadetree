require "test_helper"

# #616: what moving to a smaller plan changes, from the plans' own limits and features.
class Billing::PlanChangesTest < ActiveSupport::TestCase
  test "each limit that gets smaller and each feature that goes, from the plans alone" do
    changes = Billing::PlanChanges.new(from: plans(:pro), to: plans(:free))
    assert_equal [ [ "clients_served", nil, 10, nil ], [ "team_members", 5, 2, nil ], [ "storage_bytes", 50.gigabytes, 1.gigabyte, nil ] ],
                 changes.limits.map { [ _1.key, _1.from, _1.to, _1.used ] }
    assert_equal %w[remove_powered_by message_templates automations custom_roles], changes.features.map(&:key)
    assert_nil changes.limit_for(:active_automations), "said once, with automations"
  end

  test "follows the plans as operators edit them" do
    plans(:free).update!(limits: plans(:free).limits.merge("team_members" => 5), features: { "custom_roles" => true })
    changes = Billing::PlanChanges.new(from: plans(:pro), to: plans(:free))
    assert_nil changes.limit_for(:team_members)
    assert_not changes.lost?("custom_roles")
    assert_not Billing::PlanChanges.new(from: plans(:free), to: plans(:free)).any?
  end

  test "with a business: its overrides on both plans, and its own usage" do
    business = businesses(:one)
    business.update!(plan_overrides: { "limits" => { "clients_served" => 25 }, "features" => { "automations" => true } })
    Business.where(id: business.id).update_all(storage_bytes_used: 5.gigabytes)
    changes = Billing::PlanChanges.new(from: plans(:pro), to: plans(:free), business: business.reload)
    assert_nil changes.limit_for(:clients_served), "an override is the business's own limit on any plan"
    assert_not changes.lost?("automations")
    storage = changes.limit_for(:storage_bytes)
    assert_equal 5.gigabytes, storage.used
    assert storage.over?
    assert_equal 1, changes.limit_for(:team_members).used
  end
end
