# MKT-01: words for the public site, worked out from the plans (BIL-01) so they can't drift from
# what the app enforces.
module MarketingHelper
  # Plan features that a plan can list before the feature itself ships: shown as "coming soon"
  # rather than promised. Remove a key here when its spec merges (SMS).
  COMING_SOON = %w[sms].freeze

  # #615: trial-first calls to action, worded from the trial every new business gets (BIL-05),
  # or "Start free" when there's no trial (TRIAL_DAYS=0). In the page's language (PLT-24).
  #   trial_cta              # => "Start your 14-day Pro trial"
  #   trial_cta(free_plan)   # => "Start free (includes a 14-day Pro trial)"
  #   trial_cta(pro_plan)    # => "Try Pro free for 14 days"
  #   trial_cta(business)    # => "Start with a Pro trial"
  def trial_cta(plan = nil)
    trial = Billing.trial_plan or return I18n.t("marketing.trial_cta.start_free")

    key = if plan.nil? then "main"
    elsif plan.free? then "free_plan"
    elsif plan == trial then "trial_plan"
    else "other_plan"
    end
    I18n.t("marketing.trial_cta.#{key}", days: Billing.trial_days, plan: trial.name)
  end

  # The nav's button on a phone, where the full wording doesn't fit: "Try Pro free".
  def trial_cta_short
    trial = Billing.trial_plan or return I18n.t("marketing.trial_cta.start_free")
    I18n.t("marketing.trial_cta.short", plan: trial.name)
  end

  # PLT-24: the trial wording is longer in Spanish, so its buttons may wrap onto a second line on
  # a phone rather than spill past the screen (one line keeps the button's usual height).
  def trial_cta_wrap(size = nil) = "h-auto whitespace-normal text-center leading-tight #{size == :lg ? "min-h-11 py-2.5" : "min-h-9 py-2"}"

  # The line under the main call to action.
  def trial_cta_note = I18n.t(Billing.trial_plan ? "marketing.trial_cta.note" : "marketing.trial_cta.note_no_trial")

  # #615: the promises repeated beside the main calls to action (both are true today: BIL-04, ACC-06).
  def cta_promises = I18n.t("marketing.cta_promises")

  # #615: plans meter clients served. "10 clients a month", "Unlimited clients".
  def plan_quota(plan)
    clients = plan.limits["clients_served"]
    clients.nil? ? I18n.t("marketing.plans.quota.unlimited") : I18n.t("marketing.plans.quota", count: clients, number: number_with_delimiter(clients))
  end

  # #615: "1 GB of photos and attachments" (metered by #625), or nil without a limit.
  def plan_storage(plan)
    size = plan_storage_size(plan) or return
    I18n.t("marketing.plans.storage", size:)
  end

  # "1 GB", or nil without a storage limit.
  def plan_storage_size(plan)
    bytes = plan.limits["storage_bytes"] or return
    number_to_human_size(bytes, precision: 3, strip_insignificant_zeros: true)
  end

  # "2 team members", "Unlimited team members".
  def plan_team(plan)
    members = plan.limits["team_members"]
    members.nil? ? I18n.t("marketing.plans.team.unlimited") : I18n.t("marketing.plans.team", count: members)
  end

  # Whole dollars when there are no cents: "$49", "$0".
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
    keys.map { [ plan_feature_label(plan, _1), COMING_SOON.include?(_1) ] }
  end

  # #615: automations say how many can be on at once where the plan has a limit ("up to 10 active").
  def plan_feature_label(plan, key)
    limit = plan.limits["active_automations"] if key == "automations"
    return I18n.t("marketing.plans.automations_limit", count: limit) if limit

    in_language(Plan::FEATURES[key], "plan_features.#{key}")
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
