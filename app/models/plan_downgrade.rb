# #622: moving to a plan with lower limits (Business → Pro, Pro → Free, a trial or comp ending).
# Nothing is ever deleted, and upgrading puts back what a downgrade paused.
#
# Before (Settings → Plan's summary, Admin::PlanChangesController): #summary(to:) lists everything
# over the new plan's limits, with the owner's choices (who stays, which location stays active),
# saved on the business (`downgrade_choices`) until the new plan takes effect.
#
# When it takes effect (Billing::PlanResolver, with the business locked), #apply!:
#
# - People: TeamLimit, with the owner's ticks kept last (#579's rule for the rest).
# - Automations: on any change of plan, if more are on than the new plan's own limit (none on a
#   plan without automations), every active one pauses, marked "Paused: over your plan's limit";
#   the owner switches on up to the limit again. A later plan whose limit fits all the paused ones
#   switches them back on; otherwise they stay paused for the owner to choose.
# - Locations (the plan loses the "locations" feature): one stays active (the owner's choice, else
#   the main one); the others become inactive (Location#inactive?), members whose default they
#   were move to the active one.
# - Storage over the new cap (#625) only stops new uploads: listed, nothing changes here.
#
# Only a change of the plan's own limits does this: a lower limit an operator sets as an override
# pauses new work (TeamLimit.frozen?, the automation limit check) and changes nothing (#594).
# Owners get one email listing what changed (BillingMailer#plan_lowered, or #moved_to_free for a
# lapse to Free), and one in-app notification.
#
#   PlanDowngrade.new(business).summary(to: pro)          # for the page
#   PlanDowngrade.new(business).apply!(from:, to:)          # => Changes, on any plan change, under the business's lock
#
# The owner's choices apply only to the change they were made for: the same plan, within
# CHOICES_LAST of choosing, and never to a trial ending or a lapse (unpaid, a comp ending), which
# always use the defaults. Any plan change, or keeping the current plan, clears them.
#   PlanDowngrade.new(business).restore!(from:, to:)        # an upgrade: locations and automations back
class PlanDowngrade
  # What the summary page shows for a lower plan.
  Summary = Data.define(:plan, :team, :team_limit, :members, :automations, :automation_limit, :locations, :kept_location,
                        :features_lost, :storage_used, :storage_limit) do
    def team_over? = team.present? && (team.deactivate.any? || team.withdraw.any? || team.still_over)
    def automations_over? = automations.any?
    def locations_over? = locations.size > 1
    def storage_over? = !storage_used.nil? && !storage_limit.nil? && storage_used > storage_limit
    def anything_over? = team_over? || automations_over? || locations_over? || storage_over?
  end

  # What a downgrade changed, as plain values (for the email, the notification and the history).
  Changes = Data.define(:from_plan, :to_plan, :deactivated, :withdrawn, :still_over, :automations_paused, :automation_limit,
                        :kept_location, :inactive_locations, :moved_members, :features_lost, :storage_over) do
    def self.none(from_plan:, to_plan:)
      new(from_plan:, to_plan:, deactivated: [], withdrawn: [], still_over: false, automations_paused: [], automation_limit: nil,
          kept_location: nil, inactive_locations: [], moved_members: [], features_lost: [], storage_over: false)
    end

    def self.from_h(hash) = new(**hash.to_h.symbolize_keys.slice(*members))

    # Something was deactivated, withdrawn, paused or made inactive.
    def any? = deactivated.any? || withdrawn.any? || still_over || automations_paused.any? || inactive_locations.any?
    def to_h = super.transform_keys(&:to_s)

    # What changed, in words, for the email: [[heading, sentence, items]].
    # The plans' limits and features these sections speak for, so the moved-to-Free email's list of
    # what changed (#616) doesn't say them a second time.
    def covered_keys
      [ ("team_members" if deactivated.any? || withdrawn.any? || still_over),
        ("automations" if automations_paused.any?), ("active_automations" if automations_paused.any?),
        ("locations" if inactive_locations.any?), ("storage_bytes" if storage_over) ].compact
    end

    def sections
      list = []
      if deactivated.any? || withdrawn.any? || still_over
        people = deactivated.map { "#{_1["name"]}#{" (taken off #{_1["visits"]} open #{"visit".pluralize(_1["visits"].to_i)})" if _1["visits"].to_i.positive?}" }
        people += withdrawn.map { "Invitation to #{_1} withdrawn (they were told by email)" }
        sentence = "#{to_plan} includes fewer people. #{"These people were deactivated: the most recently joined first, unless you chose who stays. " if deactivated.any?}" \
                   "Owners are never deactivated. Visits nobody else was on show under Not assigned on the schedule, and you can reactivate someone from the Team page when there's room."
        sentence += " Your owners alone are more than #{to_plan} includes, so new quotes and visits wait until you upgrade." if still_over
        list << [ "People", sentence, people ]
      end
      if automations_paused.any?
        list << [ "Automations", if automation_limit.to_i.zero?
                                   "#{to_plan} doesn't include automations, so all of yours are paused and marked “#{AutomationRule::OVER_LIMIT}”. " \
                                     "Nothing they would have sent is sent later. A plan with room for them all switches them back on."
                                 else
                                   "#{to_plan} includes #{automation_limit} active #{"automation".pluralize(automation_limit)}, so all of yours are paused and marked " \
                                     "“#{AutomationRule::OVER_LIMIT}”. Nothing they would have sent is sent later. Switch on up to #{automation_limit} again in Settings → Automations."
                                 end, automations_paused ]
      end
      if inactive_locations.any?
        moved = " New documents from #{moved_members.to_sentence} now start at #{kept_location}." if moved_members.any?
        list << [ "Locations", "#{to_plan} includes one location, so #{kept_location} stays active. Work already booked at the others (jobs, visits, invoices and payments) " \
                               "carries on to the end, but no new requests, quotes, jobs or visits start there. Their records stay as they were.#{moved}", inactive_locations ]
      end
      lost = features_lost.filter_map { Plan::FEATURES[_1] }
      if lost.any?
        notes = (features_lost - (automations_paused.any? ? [ "automations" ] : [])).filter_map { FEATURE_NOTES[_1] } # automations have their own section
        list << [ "Turned off", notes.join(" ").presence || "These aren't part of #{to_plan}.", lost ]
      end
      if storage_over
        list << [ "Photos and attachments", "You're using more space than #{to_plan} includes. Nothing is deleted, but new uploads wait until you're under it.", [] ]
      end
      list
    end
  end

  # Features whose loss is explained in its own words on the summary and in the email.
  FEATURE_NOTES = {
    "automations" => "Your automations stop running until you choose a plan with them. Nothing scheduled meanwhile is sent later.",
    "message_templates" => "Messages you've already edited keep sending as they are, but can't be changed.",
    "custom_roles" => "People on a custom role keep it and keep working; roles can't be changed or given to anyone new.",
    "locations" => nil, # its own section
    "remove_powered_by" => "“Powered by Shadetree” shows again on your client pages and emails."
  }.freeze

  # A choice that isn't one of the summary's (a location that isn't offered).
  class InvalidChoice < StandardError; end

  CHOICES_LAST = 45.days
  # Moves to a lower plan nobody chose on the summary: the defaults apply.
  DEFAULT_REASONS = %w[trial_ended unpaid comp_ended].freeze

  def initialize(business)
    @business = business
  end

  attr_reader :business

  def entitlements = @entitlements ||= Entitlements.for(business)

  # Whether `to` is lower than `from` for this business: a limit goes down or a feature goes off,
  # overrides included. Choosing such a plan goes through the summary first. A smaller storage cap
  # alone isn't: it only stops new uploads once over it (#625), and the summary lists that.
  def self.lower?(business, from:, to:)
    return false if from.nil? || from == to

    entitlements = Entitlements.for(business)
    Plan::LIMITS.keys.excluding(*Plan::SIZE_LIMITS).any? do |key|
      next false if key == "active_automations" && !entitlements.feature?(:automations, plan: from) # no automations to limit

      old, new = entitlements.limit(key, plan: from), entitlements.limit(key, plan: to)
      !new.nil? && (old.nil? || new < old)
    end || Plan::FEATURES.keys.any? { entitlements.feature?(_1, plan: from) && !entitlements.feature?(_1, plan: to) }
  end

  # Whether the plan's own limit goes down from one plan to another, with no operator override
  # deciding it instead (TeamLimit.reduced? for the team).
  def self.reduced?(business, key, from:, to:)
    return false if business.plan_overrides.fetch("limits", {}).key?(key)

    old, new = from&.limits&.[](key), to.limits[key]
    !new.nil? && (old.nil? || new < old)
  end

  # Whether the plan's own feature goes off, with no override deciding it.
  def self.lost?(business, key, from:, to:)
    return false if business.plan_overrides.fetch("features", {}).key?(key)

    from&.features&.[](key) == true && to.features[key] != true
  end

  def choices = business.downgrade_choices.to_h

  # The saved choices, if they were made for this change: the same plan, recently, and not a
  # trial ending or a lapse.
  def choices_for(to, reason: nil)
    chosen_at = Time.zone.parse(choices["chosen_at"].to_s) rescue nil
    return {} unless choices["plan"] == to.key && chosen_at && chosen_at > CHOICES_LAST.ago && !DEFAULT_REASONS.include?(reason)

    choices
  end

  # The plan's own automation limit after a change to `to`: 0 on a plan without automations, nil
  # for unlimited, or :override when an operator's override decides it (then nothing pauses).
  def self.automation_limit(business, to)
    overrides = business.plan_overrides
    return :override if overrides.fetch("limits", {}).key?("active_automations") || overrides.fetch("features", {}).key?("automations")

    to.features["automations"] == true ? to.limits["active_automations"] : 0
  end

  # The summary for choosing `to`, with the owner's choices so far (`keep`: member uids,
  # `location`: a location uid), else the saved ones for `to`, else the defaults.
  def summary(to:, keep: choices_for(to)["members"], location: choices_for(to)["location"])
    Tenancy.with_business(business) do
      team_limit = entitlements.limit(:team_members, plan: to)
      team = (TeamLimit.new(business, limit: team_limit, keep: keep.nil? ? default_keep(team_limit) : keep).preview if team_limit)
      automation_limit = self.class.automation_limit(business, to)
      active = AutomationRule.active.order(:name).to_a
      over_automations = automation_limit.is_a?(Integer) && active.size > automation_limit
      locations = offered_locations(to)
      Summary.new(plan: to, team:, team_limit:, members: business.business_users.active.includes(:user).sort_by { [ _1.owner? ? 0 : 1, _1.created_at, _1.id ] },
                  automations: over_automations ? active : [], automation_limit: (automation_limit if over_automations),
                  locations:, kept_location: kept_location(locations, location), features_lost: features_lost(to),
                  storage_used: entitlements.used(:storage_bytes), storage_limit: entitlements.limit(:storage_bytes, plan: to))
    end
  end

  # Saves the owner's choices for a change to `to`. More people than there's room for, or a
  # location the summary doesn't offer, is refused (InvalidChoice). Another business's members
  # are ignored.
  def choose!(to:, keep:, location:)
    keep = Array(keep).map(&:to_s)
    members = Tenancy.with_business(business) { business.business_users.active.to_a }
    keep &= members.reject(&:owner?).map(&:uid)
    limit = entitlements.limit(:team_members, plan: to)
    room = limit && limit - members.count(&:owner?)
    raise InvalidChoice, too_many_message(to, limit, keep.size - [ room, 0 ].max) if room && keep.size > [ room, 0 ].max

    offered = Tenancy.with_business(business) { offered_locations(to) }
    if location.present? && offered.any?
      chosen = offered.find { _1.uid == location.to_s } or raise InvalidChoice, "Choose one of the locations listed to stay active."
    end
    business.update_columns(downgrade_choices: { "plan" => to.key, "members" => keep, "location" => chosen&.uid,
                                                 "chosen_at" => Time.current.iso8601 }.compact)
  end

  def too_many_message(plan, limit, extra)
    "#{plan.name} includes #{pluralize(limit, "person")}, counting the owners. Uncheck #{pluralize(extra, "more person")} to choose who stays."
  end

  # The defaults when nobody has chosen: everyone #579's rule keeps.
  def default_keep(limit)
    TeamLimit.new(business, limit:).preview.then { |outcome| business.business_users.active.reject(&:owner?).map(&:uid) - outcome.deactivate.map(&:uid) }
  end

  # Applies a change of plan that took effect, with the business locked. Returns the Changes;
  # tells the Owners when the plan went down or something was paused (reason: why a business
  # moved to Free, for that email; a trial ending or a lapse ignores the saved choices).
  def apply!(from:, to:, reason: nil)
    changes = Changes.none(from_plan: from.name, to_plan: to.name).to_h
    chosen = choices_for(to, reason:)
    Tenancy.with_business(business) do
      apply_team(from, to, chosen, changes)
      apply_automations(to, changes)
      apply_locations(from, to, chosen, changes)
      changes["features_lost"] = Plan::FEATURES.keys.select { self.class.lost?(business, _1, from:, to:) }
      storage_used, storage_limit = entitlements.used(:storage_bytes), entitlements.limit(:storage_bytes)
      changes["storage_over"] = !storage_used.nil? && !storage_limit.nil? && storage_used > storage_limit
      business.update_columns(downgrade_choices: {}) if business.downgrade_choices.present? # used once, or not at all
      result = Changes.from_h(changes)
      record(result)
      notify(result, from:, to:, reason:)
      result
    end
  end

  # A change that allows more: inactive locations (archived ones too) take work again when the plan
  # has locations, and automations paused over a limit switch back on when the new limit fits all
  # of them (otherwise they stay paused for the owner to choose).
  def restore!(from:, to:)
    Tenancy.with_business(business) do
      if entitlements.feature?(:locations) && Location.where.not(inactive_at: nil).exists?
        Location.where.not(inactive_at: nil).update_all(inactive_at: nil, updated_at: Time.current)
        business.reload_working_location
      end
      return unless entitlements.feature?(:automations)

      limit = entitlements.limit(:active_automations)
      paused = AutomationRule.paused_over_limit.pluck(:id)
      return if paused.empty? || (limit && AutomationRule.active.count + paused.size > limit)

      AutomationRule.where(id: paused).update_all(enabled: true, paused_over_limit_at: nil, updated_at: Time.current)
    end
  end

  private

  def pluralize(count, word) = ActionController::Base.helpers.pluralize(count, word)

  def kept_location(locations, uid)
    return if locations.empty?

    locations.find { _1.uid == uid.to_s } || locations.find(&:primary?) || locations.first
  end

  def features_lost(to) = Plan::FEATURES.keys.select { entitlements.feature?(_1) && !entitlements.feature?(_1, plan: to) }

  # Locations the owner chooses between when `to` has one location: every one taking work, when
  # there's more than one.
  def offered_locations(to)
    return [] if entitlements.feature?(:locations, plan: to)

    locations = Location.active.ordered.to_a
    locations.size > 1 ? locations : []
  end

  def apply_team(from, to, chosen, changes)
    return unless TeamLimit.reduced?(business, from:, to:)

    limit = TeamLimit.new(business, keep: chosen["members"] || [])
    outcome = limit.enforce!
    changes.merge!("deactivated" => limit.deactivated, "withdrawn" => outcome.withdraw.map(&:email), "still_over" => outcome.still_over)
  end

  # Any change of plan: over the new plan's own limit, every active automation pauses.
  def apply_automations(to, changes)
    limit = self.class.automation_limit(business, to)
    return unless limit.is_a?(Integer)

    active = AutomationRule.active.order(:name).pluck(:id, :name)
    return if active.size <= limit

    AutomationRule.where(id: active.map(&:first)).update_all(enabled: false, paused_over_limit_at: Time.current, updated_at: Time.current)
    changes.merge!("automations_paused" => active.map(&:last), "automation_limit" => limit)
  end

  def apply_locations(from, to, chosen, changes)
    return unless self.class.lost?(business, "locations", from:, to:)

    locations = Location.active.ordered.to_a
    return if locations.size < 2

    kept = kept_location(locations, chosen["location"])
    others = locations - [ kept ]
    Location.where(id: others.map(&:id)).update_all(inactive_at: Time.current, updated_at: Time.current)
    moved = others.flat_map { _1.move_members_to(kept) }.select(&:active?).map { _1.user.full_name }.sort_by(&:downcase)
    business.reload_working_location
    changes.merge!("kept_location" => kept.name, "inactive_locations" => others.map(&:name), "moved_members" => moved)
  end

  # The history's entry (the team's own is TeamLimit's "team_reduced").
  def record(changes)
    return if changes.automations_paused.empty? && changes.inactive_locations.empty?

    BillingEvent.record!("plan_lowered", details: { "paused" => changes.automations_paused.size, "inactive" => changes.inactive_locations.size }.select { |_, v| v.positive? })
  end

  def notify(changes, from:, to:, reason:)
    if to.default && reason && !from.free?
      BillingMailer.notify_owners(business, :moved_to_free, from_plan: changes.from_plan, from_plan_key: from.key, reason:, changes: changes.to_h)
    elsif self.class.lower?(business, from:, to:) || changes.any?
      BillingMailer.notify_owners(business, :plan_lowered, changes: changes.to_h)
    end
    return unless changes.any?

    NotificationType.deliver("team_limit_applied", business:, title: notification_title(changes),
                             body: changes.deactivated.map { _1["name"] }.to_sentence.presence,
                             path: Rails.application.routes.url_helpers.admin_plan_path, email: false)
  end

  def notification_title(changes)
    parts = [ (pluralize(changes.deactivated.size, "person") + " deactivated" if changes.deactivated.any?),
              ("#{pluralize(changes.withdrawn.size, "invitation")} withdrawn" if changes.withdrawn.any?),
              ("#{pluralize(changes.automations_paused.size, "automation")} paused" if changes.automations_paused.any?),
              ("#{changes.inactive_locations.to_sentence} inactive" if changes.inactive_locations.any?) ].compact
    lead = "#{business.name} is now on #{changes.to_plan}"
    lead += parts.any? ? ": #{parts.to_sentence}" : ""
    changes.still_over ? "#{lead}. Your owners are more than it includes, so new quotes and visits are on hold" : lead
  end
end
