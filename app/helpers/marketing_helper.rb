# MKT-01: words for the public site, worked out from the plans (BIL-01) so they can't drift from
# what the app enforces.
module MarketingHelper
  # Plan features that a plan can list before the feature itself ships: shown as "coming soon"
  # rather than promised. Remove a key here when its spec merges (SMS).
  COMING_SOON = %w[sms].freeze

  # #615: trial-first calls to action, worded from the trial every new business gets (BIL-05),
  # or "Start free" when there's no trial (TRIAL_DAYS=0).
  #   trial_cta              # => "Start your 14-day Pro trial"
  #   trial_cta(free_plan)   # => "Start free (includes a 14-day Pro trial)"
  #   trial_cta(pro_plan)    # => "Try Pro free for 14 days"
  #   trial_cta(business)    # => "Start with a Pro trial"
  def trial_cta(plan = nil)
    trial, days = Billing.trial_plan, Billing.trial_days
    return "Start free" unless trial

    if plan.nil? then "Start your #{days}-day #{trial.name} trial"
    elsif plan.free? then "Start free (includes a #{days}-day #{trial.name} trial)"
    elsif plan == trial then "Try #{trial.name} free for #{days} days"
    else "Start with a #{trial.name} trial"
    end
  end

  # #616: the pricing question on what happens after the trial. One string per piece, with
  # %{placeholders}, so #609 can move each to a locale key as it is; the list is joined with
  # to_sentence (which follows the locale's connectors). Values come from the plans.
  TRIAL_END_COPY = {
    question: "What happens after the %{days}-day trial?",
    moves: "If you haven’t chosen a plan, your business moves to %{free} by itself. You never gave a card, so nothing is charged.",
    compared: "Compared with %{trial}: %{changes}.",
    limit: "%{label} from %{from} to %{to}",
    feature_off: "%{feature} turns off",
    features_off: "%{features} turn off",
    powered_by: "“Powered by Shadetree” returns",
    nothing_deleted: "Nothing is deleted: anything above %{free}’s limits stays, but new work beyond them waits until there’s room, and a bigger team is brought within %{free}’s size (see “Do you charge per person?”).",
    any_time: "You can choose a plan any time, before or after the trial ends."
  }.freeze

  # [question, answer] for the pricing page's questions, or nil without a trial (or when the trial
  # is of Free).
  def trial_end_faq(free)
    trial = Billing.trial_plan
    return unless trial && free && trial != free

    copy = TRIAL_END_COPY
    changes = trial_end_changes(Billing::PlanChanges.new(from: trial, to: free))
    answer = [ format(copy[:moves], free: free.name),
               (format(copy[:compared], trial: trial.name, changes:) if changes),
               format(copy[:nothing_deleted], free: free.name), copy[:any_time] ].compact.join(" ")
    [ format(copy[:question], days: Billing.trial_days), answer ]
  end

  # "clients served a month from unlimited to 10; team members from 5 to 2; …; editable message
  # templates, automations and custom roles turn off; and “Powered by Shadetree” returns", or nil.
  def trial_end_changes(changes)
    copy = TRIAL_END_COPY
    items = changes.limits.map do |change|
      format(copy[:limit], label: Plan::LIMITS.fetch(change.key).downcase_first,
                           from: plan_limit_label(change.key, change.from).downcase_first, to: plan_limit_label(change.key, change.to).downcase_first)
    end
    off = changes.features.reject { _1.key == "remove_powered_by" }.map { Plan::FEATURES.fetch(_1.key).downcase_first }
    items << (off.one? ? format(copy[:feature_off], feature: off.first) : format(copy[:features_off], features: off.to_sentence)) if off.any?
    items << copy[:powered_by] if changes.lost?("remove_powered_by")
    items.to_sentence(words_connector: "; ", last_word_connector: "; and ", two_words_connector: "; and ") if items.any?
  end

  # The nav's button on a phone, where the full wording doesn't fit: "Try Pro free".
  def trial_cta_short = (trial = Billing.trial_plan) ? "Try #{trial.name} free" : "Start free"

  # The line under the main call to action.
  def trial_cta_note = Billing.trial_plan ? "No card needed. Keep Free after, or pick a plan." : "No card needed."

  # #615: the promises repeated beside the main calls to action (both are true today: BIL-04, ACC-06).
  CTA_PROMISES = [ "No contracts, cancel anytime", "Export your data anytime" ].freeze

  # #615: plans meter clients served. "10 clients a month", "Unlimited clients".
  def plan_quota(plan)
    clients = plan.limits["clients_served"]
    clients.nil? ? "Unlimited clients" : "#{number_with_delimiter(clients)} #{"client".pluralize(clients)} a month"
  end

  # #615: "1 GB of photos and attachments" (metered by #625), or nil without a limit.
  def plan_storage(plan)
    bytes = plan.limits["storage_bytes"] or return
    "#{number_to_human_size(bytes, precision: 3, strip_insignificant_zeros: true)} of photos and attachments"
  end

  # "2 team members", "Unlimited team members".
  def plan_team(plan)
    members = plan.limits["team_members"]
    members.nil? ? "Unlimited team members" : "#{members} team #{"member".pluralize(members)}"
  end

  # Whole dollars when there are no cents: "$49", "$0".
  def plan_price(money) = money.format.delete_suffix(".00")

  # What a year costs per month, to the cent below: "$15.83".
  def plan_annual_monthly(plan) = plan_price(Money.new(plan.annual_price_cents / 12, plan.currency))

  # How many months a year's price saves against paying monthly ("2 months free"), or nil.
  def plan_annual_saving(plan)
    return unless plan_yearly?(plan)

    months = ((plan.monthly_price_cents * 12) - plan.annual_price_cents) / plan.monthly_price_cents
    "#{months} #{"month".pluralize(months)} free" if months.positive?
  end

  # Whether a paid plan has a yearly price to show (0 means it has no yearly option).
  def plan_yearly?(plan) = !plan.free? && plan.monthly_price_cents.positive? && plan.annual_price_cents.positive?

  # The features this plan adds over the one before it, as [label, coming_soon?].
  def plan_new_features(plan, previous)
    keys = Plan::FEATURES.keys.select { plan.features[_1] && !(previous&.features&.dig(_1)) }
    keys.map { [ Plan::FEATURES[_1], COMING_SOON.include?(_1) ] }
  end
end
