require "test_helper"

# #579: a smaller plan's team size applies the moment the plan changes: invitations that don't fit
# are withdrawn (the oldest keep their places), then the most recently joined are deactivated
# (never an Owner, their open visits left unassigned), and the Owners are told. While still over,
# new quotes and visits wait (TeamLimit.frozen?).
class TeamLimitTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  include ActiveJob::TestHelper

  setup do
    travel_to Time.utc(2026, 11, 24, 15)
    @business = businesses(:one)
    @owner = users(:one)
    @business.update!(plan_overrides: {})
    # On a Business-plan trial (unlimited people) that ends tomorrow.
    @business.update_columns(trial_plan_id: plans(:business).id, trial_ends_at: 1.day.from_now)
    resolve!
    assert_equal plans(:business), @business.plan
  end

  def resolve!(at: Time.current) = travel_to(at) { @business.with_lock { Billing::PlanResolver.apply!(@business) } }

  def join(name, at:)
    user = User.create!(email: "#{name.downcase}-#{SecureRandom.hex(3)}@example.com", password: "password123", first_name: name, last_name: "Test", confirmed_at: Time.current)
    travel_to(at) { BusinessUser.create!(user:, business: @business, role: "technician") }
    user
  end

  def invite(email, at:)
    travel_to(at) { as_business(@business) { Invitation.create!(email:, role: "technician", invited_by: @owner) } }
  end

  def membership(user) = @business.business_users.find_by!(user:)

  test "the trial ends on Free with 5 people: the owner stays, the two newest go, invitations go first, all within the day" do
    early = join("Early", at: 30.days.ago)
    middle = join("Middle", at: 20.days.ago)
    late = join("Late", at: 10.days.ago)
    latest = join("Latest", at: 5.days.ago)
    old_invite = invite("old@example.com", at: 3.days.ago)
    new_invite = invite("new@example.com", at: 1.day.ago)
    # Latest is on a visit with Early, and alone on another.
    shared, alone = as_business(@business) do
      client = Client.create!(display_name: "Maria Lopez", contact_methods_attributes: [ { kind: "phone", value: "5550100100" } ])
      job = Job.create!(client:, title: "Spring cleanup")
      [ [ latest, early ], [ latest ] ].map { |crew| job.visits.new(scheduled_on: Date.new(2026, 11, 30), assignee_ids: crew.map(&:id)).tap { _1.schedule!(by: @owner) } }
    end

    # One "withdrawn" per invitation, and for the owner one "moved to Free" listing the changes (#622).
    assert_enqueued_email_with InvitationMailer, :withdrawn, params: { email: "new@example.com", business_name: @business.name, role_name: "Technician" } do
      assert_enqueued_emails(3) { resolve!(at: 1.day.from_now + 1.minute) }
    end
    assert_equal plans(:free), @business.reload.plan
    assert_equal [ true, true, false, false, false ], [ @owner, early, middle, late, latest ].map { membership(_1).active? }
    as_business(@business) do
      assert_equal [ :revoked, :revoked ], [ old_invite.reload.status, new_invite.reload.status ]
      assert_equal [ early.id ], shared.reload.assignments.map(&:user_id)
      assert_empty alone.reload.assignments, "left for Not assigned"
      assert_equal "reassigned", alone.events.last.kind
      assert_equal [ "team_reduced", "3 deactivated, 2 invitations withdrawn" ], [ BillingEvent.recent.first.kind, BillingEvent.recent.first.summary ]
      notice = Notification.where(user: @owner, kind: "team_limit_applied").sole
      assert_match "3 people deactivated and 2 invitations withdrawn", notice.title
      assert_equal "Latest Test, Late Test, and Middle Test", notice.body
    end
    assert_not TeamLimit.frozen?(@business), "back within the plan"
    assert_nil @business.reload.team_over_limit_since
  end

  test "only some invitations fit: the oldest keep their places, and each other invitee is emailed" do
    join("Member", at: 10.days.ago)
    @business.update!(plan_overrides: { "limits" => { "team_members" => 4 } })
    oldest = invite("oldest@example.com", at: 3.days.ago)
    newest = invite("newest@example.com", at: 1.day.ago)
    @business.update!(plan_overrides: { "limits" => { "team_members" => 3 } }) # Shadetree lowered it: over, but nobody removed
    assert TeamLimit.frozen?(@business)

    outcome = TeamLimit.new(@business).preview
    assert_equal [ [ newest ], [] ], [ outcome.withdraw, outcome.deactivate ]
    assert_enqueued_email_with InvitationMailer, :withdrawn, params: { email: "newest@example.com", business_name: @business.name, role_name: "Technician" } do
      @business.with_lock { TeamLimit.new(@business).enforce! }
    end
    as_business(@business) { assert_equal [ :pending, :revoked ], [ oldest.reload.status, newest.reload.status ] }
    assert_not TeamLimit.frozen?(@business)
  end

  test "owners alone over the plan: nobody can be deactivated, so new work waits until there's room" do
    second = join("Second", at: 5.days.ago)
    membership(second).update!(role: "owner")
    third = join("Third", at: 2.days.ago)
    membership(third).update!(role: "owner")

    resolve!(at: 1.day.from_now + 1.minute)
    assert @business.business_users.active.owners.count == 3
    assert TeamLimit.frozen?(@business)
    notice = as_business(@business) { Notification.where(user: @owner, kind: "team_limit_applied").sole }
    assert_equal "Test Business One is now on Free. Your owners are more than it includes, so new quotes and visits are on hold", notice.title
    assert_equal "Test Business One has more people than its Free plan includes (3 of 2), so new quotes and new visits wait. Deactivate someone on the Team page, or upgrade on Settings → Plan.",
                 TeamLimit.frozen_message(@business)
    assert @business.reload.team_over_limit_since
    assert_includes TeamLimit.over_limit_business_ids, @business.id

    # Making one of them a technician isn't enough on its own (3 people); deactivating them is.
    membership(third).update!(role: "technician")
    membership(third).deactivate!(by: @owner)
    assert_not TeamLimit.frozen?(@business)
    assert_nil @business.reload.team_over_limit_since
  end

  test "upgrading clears the freeze and never reactivates anyone" do
    gone = join("Gone", at: 2.days.ago)
    join("Kept", at: 9.days.ago)
    resolve!(at: 1.day.from_now + 1.minute)
    assert_not membership(gone).active?

    travel 2.days
    @business.update!(comp_plan: plans(:business), comp_ends_at: nil)
    resolve!
    assert_equal plans(:business), @business.reload.plan
    assert_not membership(gone).reload.active?
  end

  test "an invitation accepted after the downgrade (before anything else ran) is refused under the lock" do
    join("A", at: 9.days.ago)
    invitation = invite("late@example.com", at: 1.day.ago)
    accepter = User.create!(email: "late@example.com", password: "password123", first_name: "Late", confirmed_at: Time.current)
    # The plan dropped by Shadetree's own hand (no cleanup ran): the invitation's place is gone.
    @business.update!(plan_overrides: { "limits" => { "team_members" => 2 } })

    error = assert_raises(Invitation::NoSeats) { invitation.accept!(accepter) }
    assert_equal "Test Business One has no free seats on its plan. Ask the owner.", error.message
    assert_not @business.business_users.exists?(user: accepter)

    # Within the plan, it's accepted as before.
    @business.update!(plan_overrides: { "limits" => { "team_members" => 3 } })
    assert invitation.reload.accept!(accepter).active?
  end

  test "the hourly sweep keeps 'over since' right when invitations expire" do
    join("A", at: 9.days.ago)
    invite("soon@example.com", at: 1.day.ago)
    @business.update!(plan_overrides: { "limits" => { "team_members" => 2 } })
    assert @business.reload.team_over_limit_since

    travel Invitation::LIFETIME
    TeamLimit.sweep!
    assert_nil @business.reload.team_over_limit_since
  end

  test "a lower operator override freezes but deactivates nobody, even when the plan changes later (review probe)" do
    resolve!(at: 1.day.from_now + 1.minute) # the trial ends on Free (2) with just the owner
    a = join("A", at: 9.days.ago)
    b = join("B", at: 8.days.ago)
    @business.update!(plan_overrides: { "limits" => { "team_members" => 1 } })
    assert TeamLimit.frozen?(@business)

    travel 2.days
    @business.update!(comp_plan: plans(:business), comp_ends_at: 3.days.from_now) # an upgrade
    resolve!
    assert_equal [ true, true ], [ a, b ].map { membership(_1).reload.active? }

    resolve!(at: 4.days.from_now) # the comp ends: back on Free, the override still decides
    assert_equal plans(:free), @business.reload.plan
    assert_equal [ true, true ], [ a, b ].map { membership(_1).reload.active? }
    assert TeamLimit.frozen?(@business)
  end

  test "only a lower plan limit counts as a reduction" do
    assert TeamLimit.reduced?(@business, from: plans(:business), to: plans(:starter))
    assert TeamLimit.reduced?(@business, from: plans(:starter), to: plans(:free))
    assert_not TeamLimit.reduced?(@business, from: plans(:free), to: plans(:starter))
    assert_not TeamLimit.reduced?(@business, from: plans(:starter), to: plans(:business))
    @business.update!(plan_overrides: { "limits" => { "team_members" => 5 } })
    assert_not TeamLimit.reduced?(@business, from: plans(:business), to: plans(:free)), "the override decides, whatever the plan"
  end

  test "inviting, resending and accepting count places on the business as committed, taken under its lock (review SF1/SF4)" do
    resolve!(at: 1.day.from_now + 1.minute) # Free: 2 people, the owner so far
    expired = invite("expired@example.com", at: 10.days.ago)
    pending = invite("pending@example.com", at: 1.minute.ago)
    stale = Business.find(@business.id).tap(&:entitlements) # loaded before the change below
    Business.find(@business.id).update!(plan_overrides: { "limits" => { "team_members" => 1 } }) # committed meanwhile

    fresh = as_business(@business) { Invitation.new(business: stale, email: "new@example.com", role: "technician", invited_by: @owner) }
    assert_not as_business(@business) { fresh.valid? }
    assert_match "Your Free plan includes 1 people", fresh.errors[:base].first

    expired.association(:business).target = stale
    assert_raises(Invitation::TeamFull) { as_business(@business) { expired.resend! } }

    pending.association(:business).target = stale
    accepter = User.create!(email: "pending@example.com", password: "password123", first_name: "P", confirmed_at: Time.current)
    assert_raises(Invitation::NoSeats) { pending.accept!(accepter) }
  end
end
