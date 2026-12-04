# MKT-01: words for the public site, worked out from the plans (BIL-01) so they can't drift from
# what the app enforces.
module MarketingHelper
  # Plan features that a plan can list before the feature itself ships: shown as "coming soon"
  # rather than promised. Remove a key here when its spec merges (SMS).
  COMING_SOON = %w[sms].freeze

  # "5 quotes a month", "Unlimited quotes" (in the page's language, PLT-24).
  def plan_quota(plan)
    quotes = plan.limits["quotes_sent"]
    quotes.nil? ? I18n.t("marketing.plans.quota.unlimited") : I18n.t("marketing.plans.quota", count: quotes, number: number_with_delimiter(quotes))
  end

  # "2 team members", "Unlimited team members".
  def plan_team(plan)
    members = plan.limits["team_members"]
    members.nil? ? I18n.t("marketing.plans.team.unlimited") : I18n.t("marketing.plans.team", count: members)
  end

  # Whole dollars when there are no cents: "$19", "$0".
  def plan_price(money) = money.format.delete_suffix(".00")

  # What a year costs per month, to the cent below: "$15.83".
  def plan_annual_monthly(plan) = plan_price(Money.new(plan.annual_price_cents / 12, plan.currency))

  # How many months a year's price saves against paying monthly ("2 months free"), or nil.
  def plan_annual_saving(plan)
    return unless plan_yearly?(plan)

    months = ((plan.monthly_price_cents * 12) - plan.annual_price_cents) / plan.monthly_price_cents
    I18n.t("marketing.plans.months_free", count: months) if months.positive?
  end

  # Whether a paid plan has a yearly price to show (0 means it has no yearly option).
  def plan_yearly?(plan) = !plan.free? && plan.monthly_price_cents.positive? && plan.annual_price_cents.positive?

  # The features this plan adds over the one before it, as [label, coming_soon?].
  def plan_new_features(plan, previous)
    keys = Plan::FEATURES.keys.select { plan.features[_1] && !(previous&.features&.dig(_1)) }
    keys.map { [ in_language(Plan::FEATURES[_1], "plan_features.#{_1}"), COMING_SOON.include?(_1) ] }
  end

  # PLT-24: words whose English lives in data rather than a locale file (plans, industries).
  # English shows the data as it is; another language uses its locale file (marketing_data.es.yml),
  # falling back to the English rather than failing the page (the key test catches the gap).
  def in_language(english, key)
    I18n.locale == I18n.default_locale ? english : I18n.t(key, default: english)
  end

  # A plan's description is operators' text (BIL-01): a plan added later without a translation
  # shows its English description on a Spanish page rather than nothing.
  def plan_description(plan)
    return plan.description if I18n.locale == I18n.default_locale

    I18n.t("plan_descriptions.#{plan.key}", default: plan.description.to_s)
  end

  def industry_name(industry) = in_language(industry.name, "industries.#{industry.key}")
  def industry_options = Industry.all.map { [ industry_name(_1), _1.key ] }
end
