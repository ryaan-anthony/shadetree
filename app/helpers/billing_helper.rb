# BIL-04: links for operators into Stripe's dashboard, in the mode the app's key is in.
module BillingHelper
  def stripe_dashboard_url(path) = "https://dashboard.stripe.com/#{"test/" unless Billing.live_mode?}#{path}"

  # BIL-01: a limit and what's used of it. A limit of none means the plan doesn't include it,
  # which "0 of 0" doesn't say.
  def plan_limit_usage(limit, used, plan)
    if limit.nil? then "#{used}, no limit"
    elsif limit.zero? then used.zero? ? "Not included on #{plan.name}" : "#{used}, not included on #{plan.name}"
    else "#{used} of #{limit}"
    end
  end

  # The plan a business moves to when nothing else applies (BIL-05), looked up once a request.
  def free_plan = @free_plan ||= Plan.default!

  # #484: what changes when a trial ends on Free, in the owner's own numbers for quotes and team
  # (owner, 2026-12-01), and a general sentence for the rest. Free's limits and features with the
  # business's overrides on top, as Entitlements resolves them. A trial counts quotes by calendar
  # month, as Free does.
  # #579: what a smaller team size would do on the day it applies (TeamLimit#preview), in words:
  # invitations withdrawn, then the most recently joined deactivated, never an Owner.
  # #579: the team size a business would have on `plan` (its overrides still apply), or nil.
  def team_limit_on(business, plan)
    limits = business.plan_overrides.fetch("limits", {})
    limits.key?("team_members") ? limits["team_members"] : plan.limits["team_members"]
  end

  # #579: the smaller plans that would change the team, with what each would do, for the warning
  # before a downgrade on Settings → Plan.
  def team_downgrades(business, plans)
    used = business.entitlements.used(:team_members)
    plans.reject { _1 == business.plan }.filter_map do |option|
      limit = team_limit_on(business, option)
      [ option, TeamLimit.new(business, limit:).preview ] if limit && limit < used
    end
  end

  def team_reduction_sentence(outcome)
    parts = []
    parts << "#{pluralize(outcome.withdraw.size, "pending invitation")} (#{outcome.withdraw.map(&:email).to_sentence}) would be withdrawn" if outcome.withdraw.any?
    parts << "#{outcome.deactivate.map { _1.user.full_name }.to_sentence} would be deactivated, as the most recently joined" if outcome.deactivate.any?
    sentence = parts.any? ? "On that day #{parts.join(", and ")}#{"; their open visits would be left unassigned" if outcome.deactivate.any?}." : ""
    sentence += " Owners are never deactivated, so new quotes and visits would wait until there's room." if outcome.still_over
    sentence += " To choose who stays, deactivate others on the Team page first." if outcome.deactivate.any?
    sentence.strip
  end

  def trial_free_changes(business)
    free = free_plan
    overrides = business.plan_overrides
    free_limit = ->(key) { overrides.fetch("limits", {}).fetch(key) { free.limits[key] } }
    free_feature = ->(key) { overrides.fetch("features", {}).fetch(key) { free.features[key] == true } }
    entitlements = business.entitlements
    lines = []
    if (limit = free_limit.call("quotes_sent"))
      sent = entitlements.used(:quotes_sent)
      lines << if entitlements.period.range.cover?(business.trial_ends_at)
        "Quotes: you've sent #{sent} this month, and #{free.name} allows #{limit} a month.#{" New quotes wait for next month." if sent >= limit}"
      else
        "Quotes: you've sent #{sent} this month. #{free.name} allows #{limit} a month, counted from the 1st."
      end
    end
    if (limit = free_limit.call("team_members"))
      people = entitlements.used(:team_members)
      lines << if people == 1 then "Team: just you so far; #{free.name} allows #{limit}."
      elsif people > limit then "Team: #{pluralize(people, "person")}, counting you and pending invitations, and #{free.name} allows #{limit}. #{team_reduction_sentence(TeamLimit.new(business, limit:).preview)}"
      else "Team: #{pluralize(people, "person")}, counting you and pending invitations, and #{free.name} allows #{limit}.#{" You can't invite more." if people >= limit}"
      end
    end
    lost = Plan::FEATURES.keys.select { entitlements.feature?(_1) && !free_feature.call(_1) }
    if lost.any?
      lines << [ "These turn off: #{lost.map { Plan::FEATURES[_1].downcase_first }.join("; ")}.",
                 ("Your automations stop running until you choose a plan with them. Nothing scheduled meanwhile is sent later." if lost.include?("automations")),
                 ("Messages you've already edited still send." if lost.include?("message_templates")) ].compact.join(" ")
    end
    lines << "Your clients, quotes, jobs and invoices all stay. Nothing is deleted."
  end

  # #289: what "1 of 5" means, where it's shown: whose quotes, which period. nil without a limit
  # (or with none included). count: false leaves the number out, for beside a big figure.
  #   "Used 1 of your 5 free quotes this month"
  #   "Used 12 of your 30 Starter quotes this billing period (trial)"
  #   "You've used all 5 free quotes this month"
  #   count: false => "Of your 5 free quotes this month" / "All 5 free quotes used this month"
  def quote_allowance(entitlements, used: entitlements.used(:quotes_sent), count: true)
    limit = entitlements.limit(:quotes_sent)
    return if limit.nil? || limit.zero?

    plan = entitlements.plan
    quotes = "#{limit} #{plan.free? ? "free" : plan.name} quotes"
    period = quote_allowance_period(entitlements)
    trial = quote_allowance_trial(entitlements)
    text = if used >= limit then count ? "You've used all #{quotes} #{period}" : "All #{quotes} used #{period}"
    else count ? "Used #{used} of your #{quotes} #{period}" : "Of your #{quotes} #{period}"
    end
    "#{text}#{trial}"
  end

  # BIL-06: what the sidebar's meter counts, in #289's words: "Free quotes this month",
  # "Starter quotes this billing period (trial)".
  def quote_allowance_label(entitlements)
    plan = entitlements.plan
    "#{plan.free? ? "Free" : plan.name} quotes #{quote_allowance_period(entitlements)}#{quote_allowance_trial(entitlements)}"
  end

  def quote_allowance_period(entitlements) = entitlements.period.billing_cycle? ? "this billing period" : "this month"
  def quote_allowance_trial(entitlements) = (" (trial)" if entitlements.business.billing_status == "trialing")

  # #289: the plan that brings a feature, for "View only on Starter. Automations come with Pro
  # and up." The first listed plan that includes it, or nil.
  def plan_with(feature) = Plan.listed.find { _1.features[feature.to_s] == true }

  def comes_with(feature)
    plan = plan_with(feature)
    plan ? "#{plan.name} and up" : "a bigger plan"
  end
end
