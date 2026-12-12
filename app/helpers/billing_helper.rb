# BIL-04: links for operators into Stripe's dashboard, in the mode the app's key is in.
module BillingHelper
  def stripe_dashboard_url(path) = "https://dashboard.stripe.com/#{"test/" unless Billing.live_mode?}#{path}"

  # BIL-01: a limit and what's used of it. A limit of none means the plan doesn't include it,
  # which "0 of 0" doesn't say.
  def plan_limit_usage(limit, used, plan, key: nil)
    if Plan::SIZE_LIMITS.include?(key.to_s) # #625: "350 MB of 1 GB"
      used = StorageUsage.size(used)
      return limit.nil? ? "#{used}, no limit" : "#{used} of #{plan_limit_label(key, limit)}"
    end

    if limit.nil? then "#{used}, no limit"
    elsif limit.zero? then used.zero? ? "Not included on #{plan.name}" : "#{used}, not included on #{plan.name}"
    else "#{used} of #{limit}"
    end
  end

  # #615: a plan's limit in the comparison: "Unlimited", "Not included", "5" or a size ("1 GB").
  def plan_limit_label(key, limit)
    return "Unlimited" if limit.nil?
    return "Not included" if limit.zero?

    Plan::SIZE_LIMITS.include?(key.to_s) ? number_to_human_size(limit, precision: 3, strip_insignificant_zeros: true) : number_with_delimiter(limit)
  end

  # #615: the row beside storage: generated documents never count toward it.
  PLAN_DOCUMENTS_LABEL = "Quotes, invoices and receipts (PDFs)"

  # #625: plans whose space is less than the business uses now. Moving to one deletes nothing;
  # new photos and attachments wait until it's back under.
  def storage_downgrades(business, plans)
    entitlements = business.entitlements
    used = entitlements.used(:storage_bytes)
    plans.reject { _1 == business.plan }.filter_map do |option|
      limit = entitlements.limit(:storage_bytes, plan: option)
      [ option, limit ] if limit && limit < used
    end
  end

  # The plan a business moves to when nothing else applies (BIL-05), looked up once a request.
  def free_plan = @free_plan ||= Plan.default!

  # #579: the smaller plans that would change the team, with what each would do, for the warning
  # before a downgrade on Settings → Plan. Each plan's team size with the business's overrides on
  # top, as Entitlements resolves it.
  def team_downgrades(business, plans)
    entitlements = business.entitlements
    used = entitlements.used(:team_members)
    plans.reject { _1 == business.plan }.filter_map do |option|
      limit = entitlements.limit(:team_members, plan: option)
      [ option, TeamLimit.new(business, limit:).preview ] if limit && limit < used
    end
  end

  # #579: what a smaller team size would do on the day it applies (TeamLimit#preview), in words:
  # invitations withdrawn, then the most recently joined deactivated, never an Owner.
  def team_reduction_sentence(outcome)
    parts = []
    parts << "#{pluralize(outcome.withdraw.size, "pending invitation")} (#{outcome.withdraw.map(&:email).to_sentence}) would be withdrawn" if outcome.withdraw.any?
    parts << "#{outcome.deactivate.map { _1.user.full_name }.to_sentence} would be deactivated, as the most recently joined" if outcome.deactivate.any?
    sentence = parts.any? ? "On that day #{parts.join(", and ")}#{"; their open visits would be left unassigned" if outcome.deactivate.any?}." : ""
    sentence += " Owners are never deactivated, so new quotes and visits would wait until there's room." if outcome.still_over
    sentence += " To choose who stays, deactivate others on the Team page first." if outcome.deactivate.any?
    sentence.strip
  end

  # #484: what changes when a trial ends on Free, in the owner's own numbers for clients served
  # (#615) and team (owner, 2026-12-01), and a general sentence for the rest. Free's limits and
  # features with the business's overrides on top, as Entitlements resolves them. A trial counts
  # clients by calendar month, as Free does.
  def trial_free_changes(business)
    free = free_plan
    overrides = business.plan_overrides
    free_limit = ->(key) { business.entitlements.limit(key, plan: free) }
    free_feature = ->(key) { overrides.fetch("features", {}).fetch(key) { free.features[key] == true } }
    entitlements = business.entitlements
    lines = []
    if (limit = free_limit.call("clients_served"))
      served = entitlements.used(:clients_served)
      lines << if entitlements.period.range.cover?(business.trial_ends_at)
        "Clients: you've served #{served} this month, and #{free.name} allows #{limit} a month.#{" New clients wait for next month; the ones you've served keep working." if served >= limit}"
      else
        "Clients: you've served #{served} this month. #{free.name} allows #{limit} a month, counted from the 1st."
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

  # #289, #615: what "1 of 10" means, where it's shown: which plan's clients, which period. nil
  # without a limit (or with none included). count: false leaves the number out, for beside a big
  # figure.
  #   "Served 1 of your 10 free clients this month"
  #   "You've served all 10 free clients this month"
  #   count: false => "Of your 10 free clients this month" / "All 10 free clients served this month"
  def client_allowance(entitlements, used: entitlements.used(:clients_served), count: true)
    limit = entitlements.limit(:clients_served)
    return if limit.nil? || limit.zero?

    plan = entitlements.plan
    clients = "#{limit} #{plan.free? ? "free" : plan.name} #{"client".pluralize(limit)}"
    period = client_allowance_period(entitlements)
    trial = client_allowance_trial(entitlements)
    text = if used >= limit then count ? "You've served all #{clients} #{period}" : "All #{clients} served #{period}"
    else count ? "Served #{used} of your #{clients} #{period}" : "Of your #{clients} #{period}"
    end
    "#{text}#{trial}"
  end

  # BIL-06: what the sidebar's meter counts: "Free clients served this month", "Pro clients served
  # this billing period (trial)". A client counts once they get a quote, a visit or an invoice.
  def client_allowance_label(entitlements)
    plan = entitlements.plan
    "#{plan.free? ? "Free" : plan.name} clients served #{client_allowance_period(entitlements)}#{client_allowance_trial(entitlements)}"
  end

  def client_allowance_period(entitlements) = entitlements.period.billing_cycle? ? "this billing period" : "this month"
  def client_allowance_trial(entitlements) = (" (trial)" if entitlements.business.billing_status == "trialing")

  # #615: the message when a new client would go over the limit, for the refusal and the send pages.
  def client_limit_message(entitlements)
    limit = entitlements.limit(:clients_served)
    resets = l(entitlements.period.resets_on)
    return "Your #{entitlements.plan.name} plan doesn't include serving clients. Upgrade to send quotes and invoices and book visits." if limit.zero?

    "Your #{entitlements.plan.name} plan includes #{pluralize(limit, "client")} #{client_allowance_period(entitlements).sub("this", "a")}, and you've reached it. " \
      "Clients you've already served keep working. New clients can wait until #{resets}, or upgrade for unlimited clients."
  end

  # #289: the plan that brings a feature, for "View only on Free. Automations come with Pro
  # and up." The first listed plan that includes it, or nil.
  def plan_with(feature) = Plan.listed.find { _1.features[feature.to_s] == true }

  def comes_with(feature)
    plan = plan_with(feature)
    plan ? "#{plan.name} and up" : "a bigger plan"
  end
end
