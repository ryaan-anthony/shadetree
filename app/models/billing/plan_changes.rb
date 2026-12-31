# #616: what changes when a business moves from one plan to a smaller one (a trial ending on
# Free, a paid plan lapsing): each limit that gets smaller and each feature that goes, worked out
# from the plans' own limits and features (never a fixed list), with the business's overrides on
# top and its own usage beside each, as Entitlements counts it. Without a business (the pricing
# page) it compares the plans alone. The words are BillingHelper's (plan_change_lines and
# friends), for the trial emails, the banner, Settings → Plan, the moved-to-Free email and the
# pricing page.
#
#   changes = Billing::PlanChanges.new(from: business.trial_plan, to: Plan.default!, business:)
#   changes.limits    # => [Limit(key: "clients_served", from: nil, to: 10, used: 4), ...]
#   changes.features  # => [Feature(key: "automations", used: 3), ...]
#
# Usage is counted (once, by Entitlements) only when the list is built; the banner passes
# usage: false.
class Billing::PlanChanges
  # from and to: the limit on each plan, nil for unlimited. used: the business's own count (bytes
  # for storage), nil without a business.
  Limit = Data.define(:key, :from, :to, :used) do
    def over? = !used.nil? && !to.nil? && used > to
    def at_or_over? = !used.nil? && !to.nil? && used >= to
  end
  # used: the usage that goes with the feature (active automations), nil when there's none.
  Feature = Data.define(:key, :used)

  # A feature's own count. When the feature goes, its limit isn't listed on its own too.
  FEATURE_USAGE = { "automations" => "active_automations", "sms" => "texts" }.freeze

  attr_reader :from, :to, :business

  # usage: false leaves the business's counts out (used is nil), for the banner on every page,
  # which shows only the plans' side (#637 review).
  def initialize(from:, to: Plan.default!, business: nil, usage: true)
    @from, @to, @business, @usage = from, to, business, usage
  end

  def entitlements = business&.entitlements

  def features
    @features ||= Plan::FEATURES.keys.select { feature?(_1, from) && !feature?(_1, to) }.map do |key|
      usage = FEATURE_USAGE[key]
      Feature.new(key:, used: usage && used(usage))
    end
  end

  def limits
    @limits ||= Plan::LIMITS.keys.filter_map do |key|
      next if lost?(FEATURE_USAGE.key(key))

      before, after = limit(key, from), limit(key, to)
      next unless smaller?(before, after)

      Limit.new(key:, from: before, to: after, used: used(key))
    end
  end

  def limit_for(key) = limits.find { _1.key == key.to_s }
  def lost?(feature) = features.any? { _1.key == feature }
  def any? = limits.any? || features.any?

  private

  def used(key) = (entitlements.used(key) if @usage && entitlements)
  def limit(key, plan) = entitlements ? entitlements.limit(key, plan:) : plan.limits[key]
  def feature?(key, plan) = entitlements ? entitlements.feature?(key, plan:) : plan.features[key] == true

  # nil is unlimited.
  def smaller?(before, after) = !after.nil? && (before.nil? || after < before)
end
