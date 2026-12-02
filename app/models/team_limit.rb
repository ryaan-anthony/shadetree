# The plan's team size after a downgrade (BIL-03, BIL-05, #579). Seats are active members plus
# pending invitations (Entitlements#used). When a smaller plan takes effect (a paid downgrade, a
# cancelled plan ending, a trial ending on Free: Billing::PlanResolver), the team is brought
# within it straight away, with no grace period:
#
# 1. Pending invitations that no longer fit are withdrawn: the oldest keep their places, and each
#    person whose invitation goes is emailed.
# 2. If members alone are still over, the most recently joined are deactivated (never an Owner).
#    Their open visits lose them (BusinessUser#deactivate!: nobody is put on in their place).
# 3. The Owners hear what changed, with the list (notification and email).
#
# Whenever a business is still over (its Owners alone are more than the plan, or Shadetree lowered
# its limit), new work is frozen (#frozen?): new quotes can't be sent and new visits can't be
# booked, until someone is deactivated or the plan goes up. Everything already under way keeps
# working. An upgrade never reactivates anyone.
#
#   TeamLimit.new(business).preview          # => who a limit of N would deactivate or withdraw
#   TeamLimit.new(business).enforce!         # under the business's lock
class TeamLimit
  # What a held automated quote send says in its log (the planned automated quote flow, #579).
  HELD = "Held: over your plan's team limit".freeze

  Outcome = Data.define(:limit, :withdraw, :deactivate, :still_over) do
    def any? = withdraw.any? || deactivate.any?
  end

  def initialize(business, limit: :plan)
    @business = business
    @limit = limit == :plan ? Entitlements.for(business).limit(:team_members) : limit
  end

  attr_reader :business, :limit

  # Who a limit would deactivate and which invitations it would withdraw (nothing for unlimited).
  def preview
    return Outcome.new(limit:, withdraw: [], deactivate: [], still_over: false) if limit.nil?

    Tenancy.with_business(business) do
      members = business.business_users.active.includes(:user).to_a
      invitations = Invitation.pending.order(:created_at, :id).to_a
      room = [ limit - members.size, 0 ].max
      extra = members.size - limit
      deactivate = extra.positive? ? members.reject(&:owner?).sort_by { [ _1.created_at, _1.id ] }.reverse.first(extra) : []
      Outcome.new(limit:, withdraw: invitations.drop(room), deactivate:, still_over: members.size - deactivate.size > limit)
    end
  end

  # Brings the team within the plan. Call with the business locked (Billing::PlanResolver holds
  # it). Returns the outcome.
  def enforce!
    outcome = preview
    return outcome unless outcome.any? || outcome.still_over # Owners alone over: they still hear why work is on hold

    Tenancy.with_business(business) do
      outcome.withdraw.each { withdraw!(_1) }
      deactivated = outcome.deactivate.map do |member|
        visits = member.deactivate!(by: nil)
        { "name" => member.user.full_name, "visits" => visits.size }
      end
      BillingEvent.record!("team_reduced", details: { "deactivated" => deactivated.size, "withdrawn" => outcome.withdraw.size,
                                                      "limit" => limit, "still_over" => (true if outcome.still_over) })
      notify_owners(outcome, deactivated)
    end
    outcome
  end

  # Whether moving from one plan to another lowers this business's team size: the plan's own limit
  # goes down (nil is unlimited) and no operator override decides it instead. Only then does a
  # plan change deactivate anyone; a lower override freezes new work but removes nobody.
  def self.reduced?(business, from:, to:)
    return false if business.plan_overrides.fetch("limits", {}).key?("team_members")

    old, new = from&.limits&.[]("team_members"), to.limits["team_members"]
    !new.nil? && (old.nil? || new < old)
  end

  # Whether new work waits: more seats used than the plan includes.
  def self.frozen?(business) = Entitlements.for(business).over_team_limit?

  # The owner-facing sentence for a refused action while frozen.
  def self.frozen_message(business)
    entitlements = Entitlements.for(business)
    "#{business.name} has more people than its #{entitlements.plan.name} plan includes (#{entitlements.used(:team_members)} of #{entitlements.limit(:team_members)}), " \
      "so new quotes and new visits wait. Deactivate someone on the Team page, or upgrade on Settings → Plan."
  end

  # Keeps businesses.team_over_limit_since in step (the operator console's "days over"): set
  # when a business goes over, cleared when it's back within its plan.
  def self.sync!(business)
    over = Entitlements.for(business).over_team_limit?
    since = business.team_over_limit_since
    return if over == since.present?

    value = (Time.current if over)
    Business.where(id: business.id).update_all(team_over_limit_since: value)
    business[:team_over_limit_since] = value
    business.clear_attribute_changes([ :team_over_limit_since ])
  end

  # Ids of every business over its team limit now, in one query (the console, the hourly sweep).
  def self.over_limit_business_ids
    limit = "CASE WHEN jsonb_exists(businesses.plan_overrides -> 'limits', 'team_members') " \
            "THEN (businesses.plan_overrides -> 'limits' ->> 'team_members')::int ELSE (plans.limits ->> 'team_members')::int END"
    used = "(SELECT count(*) FROM business_users WHERE business_users.business_id = businesses.id AND business_users.active) + " \
           "(SELECT count(*) FROM invitations WHERE invitations.business_id = businesses.id AND invitations.accepted_at IS NULL " \
           "AND invitations.revoked_at IS NULL AND invitations.expires_at > now())"
    Business.joins(:plan).where(Arel.sql("(#{limit}) IS NOT NULL AND (#{used}) > (#{limit})")).pluck(:id)
  end

  # Hourly (BillingChecksJob): corrects "over since" for businesses whose state changed without
  # a hook, such as invitations expiring.
  def self.sweep!
    over = over_limit_business_ids
    Business.where(id: over, team_over_limit_since: nil).update_all(team_over_limit_since: Time.current)
    Business.where.not(id: over).where.not(team_over_limit_since: nil).update_all(team_over_limit_since: nil)
  end

  private

  def withdraw!(invitation)
    invitation.revoke!
    mail = InvitationMailer.with(email: invitation.email, business_name: business.name, role_name: invitation.role_name)
    ActiveRecord.after_all_transactions_commit { mail.withdrawn.deliver_later }
  end

  def notify_owners(outcome, deactivated)
    withdrawn = outcome.withdraw.map(&:email)
    plan_name = Entitlements.for(business).plan.name
    parts = [ (deactivated.size == 1 ? "1 person deactivated" : "#{deactivated.size} people deactivated" if deactivated.any?),
              ("#{withdrawn.size} #{"invitation".pluralize(withdrawn.size)} withdrawn" if withdrawn.any?) ].compact
    title = if outcome.still_over
      "Your owners are more than #{plan_name} includes: new quotes and visits are on hold#{": #{parts.to_sentence}" if parts.any?}"
    else
      "Your team now fits #{plan_name}: #{parts.to_sentence}"
    end
    NotificationType.deliver("team_limit_applied", business:, title:,
                             body: deactivated.map { _1["name"] }.to_sentence.presence,
                             path: Rails.application.routes.url_helpers.admin_team_path,
                             email: ->(user) { BillingMailer.with(business:, user:, plan_name:, limit:, deactivated:, withdrawn:, still_over: outcome.still_over).team_reduced })
  end
end
