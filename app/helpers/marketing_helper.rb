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
    trial_cta_full(plan)&.lines&.first&.strip || I18n.t("marketing.trial_cta.start_free")
  end

  # The whole wording, every line (nil without a trial).
  def trial_cta_full(plan)
    trial = Billing.trial_plan or return

    key = if plan.nil? then "main"
    elsif plan.free? then "free_plan"
    elsif plan == trial then "trial_plan"
    else "other_plan"
    end
    I18n.t("marketing.trial_cta.#{key}", days: Billing.trial_days, plan: plan_name(trial))
  end

  # The line a call to action's wording puts under its button: a second line in the locale file
  # (Spanish's Free button is "Empieza gratis", with the trial note below; review of 2026-12-12).
  # English keeps it in the button, so this is nil there.
  def trial_cta_below(plan = nil)
    full = trial_cta_full(plan) or return
    full.lines.drop(1).join(" ").squish.presence
  end

  # #616: the pricing question on what happens after the trial, in the page's language
  # (marketing.trial_end, PLT-24). One string per piece; the list is built from the plans' own
  # limits and features (Billing::PlanChanges), never fixed numbers. [question, answer], or nil
  # without a trial (or when the trial is of Free).
  def trial_end_faq(free)
    trial = Billing.trial_plan
    return unless trial && free && trial != free

    changes = trial_end_changes(Billing::PlanChanges.new(from: trial, to: free))
    answer = [ I18n.t("marketing.trial_end.moves", free: plan_name(free)),
               (I18n.t("marketing.trial_end.compared", trial: plan_name(trial), changes:) if changes),
               I18n.t("marketing.trial_end.nothing_deleted", free: plan_name(free), people_question: I18n.t("pricing.index.people_question")),
               I18n.t("marketing.trial_end.any_time") ].compact.join(" ")
    [ I18n.t("marketing.trial_end.question", days: Billing.trial_days), answer ]
  end

  # "clients served a month from unlimited to 10; team members from 5 to 2; …; editable message
  # templates, automations, and custom roles turn off; and “Powered by Shadetree” returns", or nil.
  def trial_end_changes(changes)
    items = changes.limits.map do |change|
      I18n.t("marketing.trial_end.limit", label: plan_limit_name(change.key).downcase_first,
                                          from: trial_end_limit(change.key, change.from), to: trial_end_limit(change.key, change.to))
    end
    off = changes.features.reject { _1.key == "remove_powered_by" }.map { in_language(Plan::FEATURES.fetch(_1.key), "plan_features.#{_1.key}").downcase_first }
    items << I18n.t("marketing.trial_end.features_off", count: off.size, features: off.to_sentence) if off.any?
    items << I18n.t("marketing.trial_end.powered_by") if changes.lost?("remove_powered_by")
    last = I18n.t("marketing.trial_end.last_connector")
    between = I18n.t("marketing.trial_end.connector")
    items.to_sentence(words_connector: between, last_word_connector: last, two_words_connector: last) if items.any?
  end

  # A limit's name in the page's language: "Clients served a month".
  def plan_limit_name(key) = in_language(Plan::LIMITS.fetch(key), "plan_limits.#{key}")

  # One side of a limit in the list: "unlimited", "10", "50 GB".
  def trial_end_limit(key, limit)
    return I18n.t("marketing.trial_end.unlimited") if limit.nil?

    Plan::SIZE_LIMITS.include?(key) ? number_to_human_size(limit, precision: 3, strip_insignificant_zeros: true) : number_with_delimiter(limit)
  end

  # The nav's button on a phone, where the full wording doesn't fit: "Try Pro free".
  def trial_cta_short
    trial = Billing.trial_plan or return I18n.t("marketing.trial_cta.start_free")
    I18n.t("marketing.trial_cta.short", plan: plan_name(trial))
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

  # The pricing question on storage: "1 GB on Free, 50 GB on Pro, and 150 GB on Business". Every
  # plan is named, one without a limit as "unlimited", so the answer never runs empty (review of
  # 2026-12-12: plans made before #615 had no storage_bytes, and the answer read "attachments: .").
  def plan_storage_sizes(plans)
    plans.map do |plan|
      I18n.t("pricing.index.storage_size", size: plan_storage_size(plan) || I18n.t("marketing.trial_end.unlimited"), plan: plan_name(plan))
    end.to_sentence
  end

  # A pricing answer. English is one paragraph; a translation may break one into lines, where a
  # line starting "- " is a bullet (Spanish since the review of 2026-12-12).
  def faq_answer(text)
    classes = "pb-5 text-[0.9375rem] leading-relaxed text-subtle"
    lines = text.to_s.split("\n").map(&:strip).compact_blank
    return tag.p(text, class: classes) if lines.size <= 1

    blocks = lines.slice_when { |a, b| a.start_with?("- ") != b.start_with?("- ") }.map do |group|
      next safe_join(group.map { tag.p(_1) }) unless group.first.start_with?("- ")

      tag.ul(safe_join(group.map { tag.li(_1.delete_prefix("- ").upcase_first) }), class: "list-disc space-y-1 pl-5")
    end
    tag.div(safe_join(blocks), class: "#{classes} space-y-2")
  end

  # "2 team members", "Unlimited team members".
  def plan_team(plan)
    members = plan.limits["team_members"]
    members.nil? ? I18n.t("marketing.plans.team.unlimited") : I18n.t("marketing.plans.team", count: members)
  end

  # Whole dollars when there are no cents: "$49", "$0".
  def plan_price(money) = money.format.delete_suffix(".00")

  # What a year costs per month, to the nearest whole unit, for "about $16 a month" ($190 a year is $15.83).
  # Integer maths in the currency's own subunits (ADR 0013: no Float for money).
  def plan_annual_monthly(plan)
    unit = Money::Currency.new(plan.currency).subunit_to_unit
    plan_price(Money.new(((plan.annual_price_cents + (6 * unit)) / (12 * unit)) * unit, plan.currency))
  end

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

  # A plan's name as the page shows it. English shows the plan's own (operators can rename it);
  # Spanish calls Free "Gratis" in display text only (marketing_data.es.yml plan_names; owner,
  # 2026-12-12). Billing and the app keep the plan's name.
  def plan_name(plan) = in_language(plan.name, "plan_names.#{plan.key}")

  def industry_name(industry) = in_language(industry.name, "industries.#{industry.key}")
  def industry_options = Industry.all.map { [ industry_name(_1), _1.key ] }
end
