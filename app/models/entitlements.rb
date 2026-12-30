# What a business's plan allows (BIL-01), with its per-business overrides (comped limits or
# features) on top. The one place the app asks "can this business do X?" and "how much of Y
# is left?", in views, actions, jobs and emails:
#
#   entitlements = Entitlements.for(business)
#   entitlements.feature?(:remove_powered_by)     # => false on Free
#   entitlements.limit(:team_members)             # => 2, or nil for unlimited
#   entitlements.remaining(:team_members)         # => 1, or nil for unlimited
#   entitlements.within?(:team_members, adding: 1)
#
# Cheap to call: the plan comes with the business, and usage is counted once per instance.
class Entitlements
  def self.for(business) = new(business)

  attr_reader :business

  def initialize(business)
    @business = business
    @usage = {}
  end

  def plan = business.plan

  # `plan:` asks about another plan, with this business's overrides still on top (#616).
  def feature?(key, plan: self.plan)
    key = key.to_s
    raise ArgumentError, "Unknown feature #{key.inspect}" unless Plan::FEATURES.key?(key)

    overrides = business.plan_overrides.fetch("features", {})
    overrides.key?(key) ? overrides[key] == true : plan.features[key] == true
  end

  # The limit, or nil when it's unlimited. `plan:` asks what it would be on another plan, with this
  # business's overrides still on top (Settings → Plan's warnings before a downgrade, #579).
  def limit(key, plan: self.plan)
    key = key.to_s
    raise ArgumentError, "Unknown limit #{key.inspect}" unless Plan::LIMITS.key?(key)

    overrides = business.plan_overrides.fetch("limits", {})
    return 0 if key == "texts" && !feature?(:sms, plan:) # NTF-07: never "unlimited" for a plan without them
    return overrides[key] if overrides.key?(key)

    key == "texts" ? plan.limits.fetch(key, Plan::TEXTS) : plan.limits[key]
  end

  def unlimited?(key) = limit(key).nil?

  # How much is in use now (team members; storage in bytes, #625), or this period (clients served,
  # from BIL-02).
  def used(key)
    @usage[key.to_s] ||= case key.to_s
    when "team_members" then Tenancy.with_business(business) { business.business_users.active.count + Invitation.pending.count }
    when "clients_served" then period.clients_served
    when "active_automations" then Tenancy.with_business(business) { AutomationRule.where(enabled: true).count }
    when "texts" then TextAllowance.for(business).used
    when "storage_bytes" then Business.where(id: business.id).pick(:storage_bytes_used).to_i # StorageUsage keeps it current
    end
  end

  def remaining(key) = unlimited?(key) ? nil : [ limit(key) - used(key), 0 ].max

  # Whether `adding` more fits under the limit.
  def within?(key, adding: 1) = unlimited?(key) || used(key) + adding <= limit(key)

  def remove_powered_by? = feature?(:remove_powered_by)

  # #625: photos and attachments. :ok, :approaching (from WARN_AT percent) or :full (no room for
  # more: new uploads are refused, the request form hides its photos).
  def storage_state
    return :ok if unlimited?(:storage_bytes)

    used, limit = used(:storage_bytes), limit(:storage_bytes)
    if used >= limit then :full
    elsif used * 100 >= limit * WARN_AT then :approaching
    else :ok
    end
  end

  # #579: more seats used (active members and pending invitations) than the plan includes, as
  # after a downgrade whose Owners alone are over, or a lower limit Shadetree set. New quotes and
  # new visits wait while it's true (TeamLimit).
  def over_team_limit? = !unlimited?(:team_members) && used(:team_members) > limit(:team_members)

  # BIL-03, #615: clients served. A notice from WARN_AT percent of the limit, and always when one
  # is left (so small limits still get a heads-up before the block). Once the limit is reached, new
  # work (new_work?) for a client not yet served this period waits until the period resets or the
  # plan changes (no grace: owner, 2026-11-22); follow-on work and clients already served keep
  # working without limit, and requests and payments on sent invoices are never blocked.
  WARN_AT = Integer(ENV.fetch("USAGE_WARNING_PERCENT", 80)).clamp(1, 99)

  # :ok, :approaching (from WARN_AT, or one left) or :blocked (at or over the limit, including a
  # limit of 0): whether new clients can be served.
  def client_serving
    return :ok if unlimited?(:clients_served)

    used = used(:clients_served)
    limit = limit(:clients_served)
    if used >= limit then :blocked
    elsif used * 100 >= limit * WARN_AT || used == limit - 1 then :approaching
    else :ok
    end
  end

  # Whether a quote, visit or invoice for this client may go ahead: always for a client already
  # served this period, else while there's room for one more.
  def can_serve?(client) = client_serving != :blocked || period.served?(client)

  # Owner, 2026-12-09 (#615, review SF3): only starting something new for a client can wait at the
  # limit: a quote's first send, a job's first booking when the job isn't from a quote, or an
  # invoice tied to no job or quote. Follow-on work (booking an approved quote's job, more visits
  # on a job already booked, invoicing a job or quote) always goes through, and still counts.
  def self.new_work?(work)
    case work
    when Quote then true
    when Job then work.quote_id.nil? && !work.visits.exists?
    when Invoice then work.quote_id.nil? && work.job_id.nil? && !work.invoice_jobs.exists?
    else raise ArgumentError, "Not work the meter knows: #{work.class}"
    end
  end

  # The one check every guard uses (pages, and again under the lock): may this work go ahead now?
  def allows?(work) = !self.class.new_work?(work) || can_serve?(work.client)

  # The usage period (BIL-02): the calendar month on a free plan, the billing cycle on a paid one.
  def period = @period ||= UsagePeriod.for(business)

  # The team size message for invitations and reactivations (the owner counts, as do pending
  # invitations).
  def team_limit_message
    pending = Tenancy.with_business(business) { Invitation.pending.exists? }
    "Your #{plan.name} plan includes #{limit(:team_members)} people, counting you and pending invitations." \
      "#{" Revoke an invitation to make room, or see Settings → Plan." if pending}#{" See Settings → Plan." unless pending}"
  end
end
