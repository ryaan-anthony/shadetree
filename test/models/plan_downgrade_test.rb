require "test_helper"

# #622: a move to a plan with lower limits. Automations over the limit all pause, locations beyond
# one become inactive (the owner's choice stays active, else the main one), the team follows the
# owner's ticks then #579's rule, Owners get one email listing what changed, and upgrading puts
# paused automations and inactive locations back. Operator overrides change nothing here.
class PlanDowngradeTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    travel_to Time.utc(2026, 12, 9, 15)
    @business = businesses(:one)
    @owner = users(:one)
    @business.update!(plan_overrides: {})
    comp!(plans(:business))
  end

  def comp!(plan)
    @business.update_columns(comp_plan_id: plan.id, comp_ends_at: nil)
    @business.reload
    @business.with_lock { Billing::PlanResolver.apply!(@business) }
    @business.reload
    assert_equal plan, @business.plan
  end

  def automations!(count, business: @business)
    as_business(business) do
      count.times.map { AutomationRule.create!(name: "Rule #{_1 + 1}", trigger: "quote_sent", actions: [ { "type" => "notify_team", "team" => "office" } ]) }
    end
  end

  def branch(name, business: @business) = as_business(business) { Location.create!(name:) }

  def join(name, at:)
    user = User.create!(email: "#{name.downcase}-#{SecureRandom.hex(3)}@example.com", password: "password123", first_name: name, last_name: "Test", confirmed_at: Time.current)
    travel_to(at) { BusinessUser.create!(user:, business: @business, role: "technician") }
    @business.business_users.find_by!(user:)
  end

  test "Business → Pro with more than 10 active automations: all of them pause, marked, and the owner can switch on up to 10" do
    rules = automations!(12)
    off = as_business(@business) { AutomationRule.create!(name: "Was off", trigger: "quote_sent", enabled: false, actions: [ { "type" => "notify_team", "team" => "office" } ]) }

    comp!(plans(:pro))

    as_business(@business) do
      assert_equal 0, AutomationRule.active.count
      assert_equal rules.map(&:id).sort, AutomationRule.paused_over_limit.pluck(:id).sort
      assert_not off.reload.paused_over_limit?, "one already off isn't marked"
      assert_equal [ "plan_lowered", "12 automations paused" ], [ BillingEvent.recent.first.kind, BillingEvent.recent.first.summary ]

      rules.first(10).each { assert _1.reload.update(enabled: true) }
      assert_nil rules.first.reload.paused_over_limit_at, "switched on again: no longer paused by the plan"
      eleventh = rules[10].reload
      assert_not eleventh.update(enabled: true)
      assert_match "Your plan includes 10 active automations", eleventh.errors.full_messages.to_sentence
      assert eleventh.reload.paused_over_limit?
    end
  end

  test "a run scheduled for a paused automation is skipped and logged, not sent late; nothing new starts" do
    rules = automations!(11)
    quote = as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      Quote.start(client:)
    end
    run = as_business(@business) { Automation.start(rules.first, quote) }
    comp!(plans(:pro))

    as_business(@business) do
      Automation.perform(run.reload)
      assert_equal "skipped", run.reload.status
      assert_equal "Paused: over your plan's limit.", run.log.last["detail"]
      assert_no_difference -> { AutomationRun.count } do
        Automation.trigger("quote_sent", quote)
      end
    end
  end

  test "10 or fewer active automations: nothing changes" do
    automations!(10)
    comp!(plans(:pro))
    as_business(@business) { assert_equal [ 10, 0 ], [ AutomationRule.active.count, AutomationRule.paused_over_limit.count ] }
  end

  test "locations: the owner's choice stays active, the others become inactive (not archived), members move, upgrading restores" do
    north, south = branch("North yard"), branch("South yard")
    tech = join("Tech", at: 2.days.ago)
    tech.update!(default_location: north)
    PlanDowngrade.new(@business).choose!(to: plans(:pro), keep: [], location: south.uid)

    comp!(plans(:pro))

    main = @business.primary_location
    as_business(@business) do
      assert_equal [ south ], Location.active.to_a
      assert [ main, north ].all? { _1.reload.inactive? && !_1.archived? }
      assert_equal south, tech.reload.default_location
    end
    assert_equal south, @business.working_location
    assert @business.locations_paused?
    assert_not @business.location_choices?
    assert_equal({}, @business.reload.downgrade_choices, "used once")

    comp!(plans(:business))
    as_business(@business) { assert_equal 3, Location.active.count }
    assert_not @business.reload.locations_paused?
  end

  test "without a choice the main location stays active; an archived one stays archived" do
    north = branch("North yard")
    old = branch("Old yard")
    as_business(@business) { old.archive! }

    comp!(plans(:pro))

    as_business(@business) do
      assert_equal [ @business.primary_location ], Location.active.to_a
      assert north.reload.inactive?
      assert old.reload.archived?
      assert_not old.inactive?, "archived wins"
    end
  end

  test "people: the owner's ticks stay, the rest go by #579's rule" do
    early = join("Early", at: 30.days.ago)
    middle = join("Middle", at: 20.days.ago)
    late = join("Late", at: 10.days.ago)
    latest = join("Latest", at: 5.days.ago)
    newest = join("Newest", at: 1.day.ago)
    PlanDowngrade.new(@business).choose!(to: plans(:pro), keep: [ newest.uid, latest.uid, late.uid, middle.uid ], location: nil)

    comp!(plans(:pro)) # Pro: 5 people

    assert_equal [ true, true, true, true, false ], [ newest, latest, late, middle, early ].map { _1.reload.active? }
    assert_equal [ "plan_limit", "Over the plan's team size" ], [ early.deactivated_reason, early.deactivated_reason_label ]
    early.reactivate!
    assert_nil early.reload.deactivated_reason
  end

  test "ticking more people than the plan has room for is refused" do
    members = 6.times.map { join("P#{_1}", at: (10 - _1).days.ago) }
    error = assert_raises(PlanDowngrade::InvalidChoice) { PlanDowngrade.new(@business).choose!(to: plans(:pro), keep: members.map(&:uid), location: nil) }
    assert_equal "Pro includes 5 people, counting the owners. Uncheck 2 more people to choose who stays.", error.message
    assert_equal({}, @business.reload.downgrade_choices)
  end

  test "everything at once: one email to each Owner listing it all, and one in-app notification" do
    automations!(11)
    branch("North yard")
    6.times { join("P#{_1}", at: (10 - _1).days.ago) }

    assert_enqueued_emails(1) { comp!(plans(:pro)) }
    job = enqueued_jobs.find { _1["arguments"][0..1] == %w[BillingMailer plan_lowered] }
    assert job, "plan_lowered for the owner"
    changes = PlanDowngrade::Changes.from_h(ActiveJob::Arguments.deserialize(job["arguments"]).last[:params][:changes])
    assert_equal [ 2, 11, [ "North yard" ], true ], [ changes.deactivated.size, changes.automations_paused.size, changes.inactive_locations, changes.kept_location == @business.primary_location.name ]
    assert_equal %w[locations priority_support], changes.features_lost
    text = BillingMailer.with(business: @business, user: @owner, changes: changes.to_h).plan_lowered.text_part.body.to_s
    assert_match "People:", text
    assert_match "Automations: Pro includes 10 active automations, so all of yours are paused", text
    assert_match "Locations: Pro includes one location, so #{@business.primary_location.name} stays active.", text
    assert_match "- Unlimited locations", text

    notice = as_business(@business) { Notification.where(user: @owner, kind: "team_limit_applied").sole }
    assert_equal "Test Business One is now on Pro: 2 people deactivated, 11 automations paused, and North yard inactive", notice.title
    assert_equal Rails.application.routes.url_helpers.admin_plan_path, notice.path
  end

  test "a downgrade with nothing over still emails what turned off; an upgrade emails nothing" do
    assert_enqueued_email_with(BillingMailer, :plan_lowered,
                               params: { business: @business, user: @owner,
                                         changes: PlanDowngrade::Changes.none(from_plan: "Business", to_plan: "Pro").to_h.merge("features_lost" => %w[locations priority_support]) }) do
      comp!(plans(:pro))
    end
    assert_no_enqueued_emails { comp!(plans(:business)) }
  end

  test "upgrading switches paused automations back on, up to the new limit" do
    automations!(12)
    comp!(plans(:pro))
    as_business(@business) { AutomationRule.paused_over_limit.first.update!(enabled: true) }

    comp!(plans(:business))
    as_business(@business) { assert_equal [ 12, 0 ], [ AutomationRule.active.count, AutomationRule.paused_over_limit.count ] }
  end

  test "operator overrides pause new work but pause and deactivate nothing (#594)" do
    automations!(3)
    branch("North yard")
    @business.update!(plan_overrides: { "limits" => { "active_automations" => 1 }, "features" => { "locations" => false } })
    as_business(@business) do
      assert_equal 3, AutomationRule.active.count
      assert_equal 2, Location.active.count
      assert_not AutomationRule.new(name: "One more", trigger: "quote_sent", actions: [ { "type" => "notify_team", "team" => "office" } ]).valid?, "new work waits"
    end

    comp!(plans(:pro)) # the plan's own limit isn't what's lower: the overrides decide
    as_business(@business) { assert_equal [ 3, 2 ], [ AutomationRule.active.count, Location.active.count ] }
  end

  test "another business's automations and locations are untouched" do
    other = businesses(:two)
    other.update!(plan_overrides: { "features" => { "automations" => true, "locations" => true }, "limits" => { "active_automations" => nil } })
    automations!(11, business: other)
    other_location = branch("Their yard", business: other)
    automations!(11)
    comp!(plans(:pro))
    as_business(other) do
      assert_equal 0, AutomationRule.paused_over_limit.count
      assert_equal 11, AutomationRule.active.count
      assert_not other_location.reload.inactive?
    end
  end

  test "the summary lists each overage with the defaults, and the owner's saved choices" do
    automations!(11)
    north = branch("North yard")
    5.times { join("P#{_1}", at: (10 - _1).days.ago) }

    summary = PlanDowngrade.new(@business).summary(to: plans(:pro))
    assert summary.team_over?
    assert_equal 1, summary.team.deactivate.size
    assert_equal 11, summary.automations.size
    assert_equal @business.primary_location, summary.kept_location
    assert_equal %w[locations priority_support], summary.features_lost
    assert_not summary.storage_over?, "storage isn't metered yet (#625)"

    PlanDowngrade.new(@business).choose!(to: plans(:pro), keep: [], location: north.uid)
    assert_equal north, PlanDowngrade.new(@business.reload).summary(to: plans(:pro)).kept_location

    assert_not PlanDowngrade.lower?(@business, from: plans(:pro), to: plans(:business))
    assert PlanDowngrade.lower?(@business, from: plans(:business), to: plans(:pro))
  end

  test "Business → Free → Pro: automations pause on Free and stay paused on Pro, which has room for 10 of 12" do
    automations!(12)
    comp!(plans(:free))
    as_business(@business) { assert_equal [ 0, 12 ], [ AutomationRule.active.count, AutomationRule.paused_over_limit.count ] }

    comp!(plans(:pro))
    as_business(@business) do
      assert_equal [ 0, 12 ], [ AutomationRule.active.count, AutomationRule.paused_over_limit.count ], "the owner chooses which 10"
      assert AutomationRule.paused_over_limit.first.update(enabled: true)
    end

    comp!(plans(:business))
    as_business(@business) { assert_equal [ 12, 0 ], [ AutomationRule.active.count, AutomationRule.paused_over_limit.count ], "room for all: back on" }
  end

  test "Pro → Free → Pro with 3 automations: paused on Free, back on when Pro returns" do
    comp!(plans(:pro))
    automations!(3)
    assert_enqueued_emails(1) { comp!(plans(:free)) }
    as_business(@business) { assert_equal 3, AutomationRule.paused_over_limit.count }
    comp!(plans(:pro))
    as_business(@business) { assert_equal [ 3, 0 ], [ AutomationRule.active.count, AutomationRule.paused_over_limit.count ] }
  end

  test "choices apply only to the change they were made for" do
    north = branch("North yard")
    downgrade = PlanDowngrade.new(@business)

    downgrade.choose!(to: plans(:pro), keep: [], location: north.uid)
    comp!(plans(:free)) # another plan: the defaults
    as_business(@business) { assert_equal [ @business.primary_location ], Location.active.to_a }
    assert_equal({}, @business.reload.downgrade_choices, "any change clears them")

    comp!(plans(:business))
    PlanDowngrade.new(@business).choose!(to: plans(:pro), keep: [], location: north.uid)
    travel 46.days
    comp!(plans(:pro)) # chosen too long ago: the defaults
    as_business(@business) { assert_equal [ @business.primary_location ], Location.active.to_a }
  end

  test "a lapse uses the defaults, even with choices saved for that plan" do
    north = branch("North yard")
    @business.update_columns(comp_ends_at: 10.days.from_now)
    PlanDowngrade.new(@business).choose!(to: plans(:free), keep: [], location: north.uid)
    travel 11.days
    @business.with_lock { Billing::PlanResolver.apply!(@business.reload) }
    assert_equal plans(:free), @business.reload.plan
    as_business(@business) { assert_equal [ @business.primary_location ], Location.active.to_a, "comp ended: the main location stays" }
  end

  test "the owner swaps which location takes work; the active one can't be archived while others are inactive" do
    north, south = branch("North yard"), branch("South yard")
    tech = join("Tech", at: 2.days.ago)
    comp!(plans(:pro))
    main = @business.primary_location
    tech.update!(default_location: main)

    as_business(@business) do
      moved = north.reload.make_active!
      assert_equal [ tech ], moved
      assert_equal [ north ], Location.active.to_a
      assert main.reload.inactive?
      assert_equal north, tech.reload.default_location
      assert_raises(ArgumentError) { north.reload.make_active! }

      error = assert_raises(ActiveRecord::RecordInvalid) { north.archive! }
      assert_equal "Make another location active first.", error.record.errors[:base].to_sentence
      assert north.reload.taking_work?
      south.reload.archive! # an inactive one can be archived
      assert south.reload.archived?
    end
    assert_equal north, @business.reload.working_location
  end

  test "a location archived while inactive takes work when restored after an upgrade" do
    north = branch("North yard")
    comp!(plans(:pro))
    as_business(@business) { north.reload.archive! }
    comp!(plans(:business))
    as_business(@business) do
      north.reload.restore!
      assert north.reload.taking_work?
    end
  end
end
