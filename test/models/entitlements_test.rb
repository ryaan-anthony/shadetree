require "test_helper"

# BIL-01: plans and the one entitlement check: the default plan, limits (and unlimited),
# features, per-business overrides, and what's in use.
class EntitlementsTest < ActiveSupport::TestCase
  setup do
    @business = businesses(:one)
    @owner = users(:one)
  end

  test "every business is on exactly one plan; new ones get the default (Free)" do
    assert_equal plans(:free), @business.plan
    created = Business.create!(owner: @owner, name: "Second Shop", industry: "landscaping", timezone: "America/New_York")
    assert_equal plans(:free), created.plan
  end

  test "limits, features and unlimited come from the plan; overrides comp one business" do
    entitlements = @business.entitlements
    assert_equal 10, entitlements.limit(:clients_served)
    assert_not entitlements.feature?(:remove_powered_by)
    assert_raises(ArgumentError) { entitlements.feature?(:made_up) }
    assert_raises(ArgumentError) { entitlements.limit(:made_up) }

    @business.update!(plan: plans(:business))
    entitlements = @business.reload.entitlements
    assert_nil entitlements.limit(:clients_served)
    assert entitlements.unlimited?(:team_members)
    assert_nil entitlements.remaining(:team_members)
    assert entitlements.within?(:team_members, adding: 1_000)
    assert entitlements.feature?(:remove_powered_by)

    @business.update!(plan: plans(:free), plan_overrides: { "limits" => { "clients_served" => 50, "team_members" => nil }, "features" => { "remove_powered_by" => true } })
    entitlements = @business.reload.entitlements
    assert_equal 50, entitlements.limit(:clients_served)
    assert entitlements.unlimited?(:team_members), "an override can make a limit unlimited"
    assert entitlements.feature?(:remove_powered_by)
    assert Branding.new(@business).show_powered_by? == false
  end

  test "usage: team members count active members and pending invitations; distinct clients served this month" do
    Tenancy.with_business(@business) do
      entitlements = @business.entitlements
      assert_equal 1, entitlements.used(:team_members)
      assert_equal 1, entitlements.remaining(:team_members)
      Invitation.create!(email: "new@example.com", role: "technician", invited_by: @owner)
      assert_equal 2, Entitlements.for(@business).used(:team_members)
      assert_not Entitlements.for(@business).within?(:team_members)

      client = Client.create!(display_name: "Maria", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      other = Client.create!(display_name: "Ana", contact_methods_attributes: [ { kind: "phone", value: "5550100101" } ])
      UsageEvent.record!("quote_sent", Quote.start(client: other), client: other, at: 2.months.ago)
      UsageEvent.record!("quote_sent", Quote.start(client:), client:)
      UsageEvent.record!("quote_sent", Quote.start(client:), client:)
      assert_equal 1, Entitlements.for(@business).used(:clients_served), "only this month counts, and a client once"
      assert Entitlements.for(@business).period.served?(client)
      assert_not Entitlements.for(@business).period.served?(other)
    end
  end

  def serve_new_client(tag = SecureRandom.hex(3))
    client = Client.create!(display_name: "Client #{tag}", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
    UsageEvent.record!("quote_sent", Quote.start(client:), client:)
    client
  end

  test "clients served: ok, a warning from 80%, blocked for new clients at the limit with no grace; served clients and unlimited are always ok" do
    served = []
    states = Tenancy.with_business(@business) do
      (0..10).map do |used|
        served << serve_new_client unless used.zero?
        Entitlements.for(@business).client_serving
      end
    end
    assert_equal %i[ok ok ok ok ok ok ok ok approaching approaching blocked], states, "Free's 10: from 8 a warning, at 10 no new clients"
    newcomer = Tenancy.with_business(@business) { Client.create!(display_name: "New", contact_methods_attributes: [ { kind: "phone", value: "5550100199" } ]) }
    assert_not Entitlements.for(@business).can_serve?(newcomer)
    assert Entitlements.for(@business).can_serve?(served.first), "a client already served keeps working"
    @business.update!(plan_overrides: { "limits" => { "clients_served" => 0 } })
    assert_equal :blocked, Entitlements.for(@business).client_serving
    @business.update!(plan_overrides: { "limits" => { "clients_served" => nil } })
    assert_equal :ok, Entitlements.for(@business).client_serving
    assert Entitlements.for(@business).can_serve?(newcomer)
  end

  test "small limits still warn before the block: always when one is left" do
    {
      1 => %i[approaching blocked],
      2 => %i[ok approaching blocked],
      3 => %i[ok ok approaching blocked]
    }.each do |limit, expected|
      @business.update!(plan_overrides: { "limits" => { "clients_served" => limit } })
      states = Tenancy.with_business(@business) do
        UsageEvent.delete_all
        (0..limit).map do |used|
          serve_new_client("#{limit}-#{used}") unless used.zero?
          Entitlements.for(@business).client_serving
        end
      end
      assert_equal expected, states, "a limit of #{limit}"
    end
  end

  test "plans sync from the seed file without overwriting edits, and validate their keys" do
    plans(:free).update!(limits: { "clients_served" => 9, "team_members" => 2 })
    plans(:pro).destroy!
    written = Plan.sync!
    assert_includes written, "pro"
    assert_not_includes written, "free"
    assert_not_includes written, "starter", "retired (#615)"
    assert_equal 9, plans(:free).reload.limits["clients_served"]
    pro = Plan.find_by!(key: "pro")
    assert_equal [ nil, 5, 10, 50.gigabytes ], %w[clients_served team_members active_automations storage_bytes].map { pro.limits[_1] }
    bad = Plan.new(key: "x", name: "X", limits: { "widgets" => 1 }, features: { "teleport" => true })
    assert_not bad.valid?
    assert_match "unknown keys: widgets", bad.errors[:limits].join
    assert_match "unknown keys: teleport", bad.errors[:features].join
    assert_not Plan.new(key: "y", name: "Y", limits: { "clients_served" => -1 }).valid?
  end
end
