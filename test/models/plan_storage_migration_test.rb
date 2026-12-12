require "test_helper"
require Rails.root.join("db/migrate/20261212000000_add_storage_limits_to_plans.rb").to_s

# Review of 2026-12-12: plans made before #615 had no storage_bytes (unlimited, and a blank size on
# the pricing page). The migration gives each seeded plan the size in db/seeds/plans.yml, and leaves
# a plan that has one, or that isn't seeded, alone.
class PlanStorageMigrationTest < ActiveSupport::TestCase
  def migrate = ActiveRecord::Migration.suppress_messages { AddStorageLimitsToPlans.new.up }

  test "seeded plans without a storage size get the seeded one; other sizes and plans stay" do
    plans(:free).update_columns(limits: plans(:free).limits.except("storage_bytes"))
    plans(:pro).update_columns(limits: plans(:pro).limits.except("storage_bytes"))
    plans(:business).update_columns(limits: plans(:business).limits.merge("storage_bytes" => 5))
    other = Plan.create!(key: "legacy", name: "Legacy", limits: {}, features: {})

    migrate

    seeded = YAML.safe_load_file(Plan::SOURCE)
    assert_equal seeded.dig("free", "limits", "storage_bytes"), plans(:free).reload.limits["storage_bytes"]
    assert_equal seeded.dig("pro", "limits", "storage_bytes"), plans(:pro).reload.limits["storage_bytes"]
    assert_equal 5, plans(:business).reload.limits["storage_bytes"]
    assert_nil other.reload.limits["storage_bytes"]
    assert_equal seeded.dig("free", "limits", "clients_served"), plans(:free).limits["clients_served"], "other limits are kept"
  end

  test "its sizes match db/seeds/plans.yml" do
    seeded = YAML.safe_load_file(Plan::SOURCE)
    AddStorageLimitsToPlans::SIZES.each { |key, bytes| assert_equal seeded.dig(key, "limits", "storage_bytes"), bytes, key }
  end
end
