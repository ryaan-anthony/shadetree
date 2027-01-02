# BIL-04: links for operators into Stripe's dashboard, in the mode the app's key is in.
module BillingHelper
  def stripe_dashboard_url(path) = "https://dashboard.stripe.com/#{"test/" unless Billing.live_mode?}#{path}"

  # #759: what dropping the rest of this line, or this job's work, does to the quote's discount, for
  # the dialogs: "you'll owe Pat Lee $164.36 of the quote's discount. Refund it to them." Only the
  # last of the work can do anything, so the ledger is read for that line or job alone.
  def discount_if_dropped(quote, line: nil, job: nil)
    return if quote.discount_kind.blank? || quote.recurring? || !quote.approved?
    return unless quote.line_items.select { _1.to_do_quantity.positive? } == [ line ].compact

    discount_settlement(BillingLedger.if_dropped(quote, line:, job:), dropped: false)
  end

  # The same, said again once it's so (a flash notice).
  def discount_dropped_notice(quote)
    return unless quote&.approved?

    text = discount_settlement(BillingLedger.new(quote: quote.reload), dropped: true)
    " #{text}" if text
  end

  # The sentence for a ledger with nothing left to bill, or none. Before it's dropped, it follows "If
  # none of this goes ahead,".
  def discount_settlement(ledger, dropped:)
    quote = ledger.quote
    client = quote.client.display_name
    amount = ->(cents) { Money.new(cents, quote.currency).format }
    if (cents = [ ledger.discount_left_over_cents, ledger.summary[:owed] ].min) > OwedToClient::ROUNDING
      owed = OwedToClient.new(ledger)
      if owed.deposit_paid? # all that's owed, as it's settled at once; the steps work only once it's dropped
        return "#{dropped ? "You owe" : "you'll owe"} #{client} #{amount.(owed.cents)}. #{dropped ? deposit_paid_step(owed) : "The quote will then say how to put it back in their deposit."}"
      end
      return "#{client}'s invoice #{owed.invoice.number} #{dropped ? "is" : "will be"} #{amount.(cents)} too high. #{OWED_STEPS[:bill_again]}" if owed.step == :bill_again

      step = owed.step == :void ? "First void #{owed.invoice.number}: it's for work that isn't happening." : OWED_STEPS.fetch(owed.step)
      "#{dropped ? "You owe" : "you'll owe"} #{client} #{amount.(cents)} of the quote's discount. #{step}"
    elsif (cents = ledger.discount_over_given_cents) > OwedToClient::ROUNDING
      "#{dropped ? "Your invoices gave" : "your invoices will have given"} #{client} #{amount.(cents)} too much of the quote's discount. Shadetree won't bill for it. You can, on a new invoice."
    end
  end

  OWED_STEPS = {
    bill_again: "Void it and bill again.",
    bill_all_again: "Void all their invoices for this work, newest first, and bill it again.",
    refund: "Refund it to them.",
    refund_later: "Refund it once they've paid the rest.",
    void_unpaid: "Void what they haven't paid.",
    review: "A refund on it is waiting for your review.",
    rounding: "It's a rounding difference. You can leave it."
  }.freeze

  # Under "Owed to the client" on the quote, job and invoice pages: what to do about it.
  def owed_to_client_step(ledger, cents, on: nil)
    owed = OwedToClient.new(ledger, cents)
    number = owed.invoice == on ? "This invoice" : owed.invoice.number if owed.invoice
    return deposit_paid_step(owed, on:) if owed.deposit_paid?

    case owed.step
    when :bill_again then "#{number} is #{Money.new(cents, owed.invoice.currency).format} too high. #{OWED_STEPS[:bill_again]}"
    when :void then "#{number} is for work that isn't happening. Void it."
    else OWED_STEPS.fetch(owed.step)
    end
  end

  # A deposit paid for the work, so what's owed goes back into it, to refund from there.
  def deposit_paid_step(owed, on: nil)
    name = ->(invoice) { invoice == on ? "this invoice" : invoice.number }
    back = "That puts it back in their deposit, to refund."
    case owed.step
    when :refund_then_bill_again
      paid = Money.new(owed.paid.sum(&:amount_paid_cents), owed.paid.first.currency).format
      "First refund the #{paid} they paid on #{owed.paid.map(&name).to_sentence}. Then you'll see what to void and bill again."
    when :bill_again then "Void #{name.(owed.invoice)} and bill it again. #{back}"
    when :bill_all_again then "Void all their invoices for this work, newest first, and bill the finished work again. #{back}"
    when :void then "Void #{name.(owed.invoice)}: it's for work that isn't happening."
    else OWED_STEPS.fetch(owed.step)
    end
  end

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
    downgrade_options(business, plans).filter_map do |option|
      limit = entitlements.limit(:storage_bytes, plan: option)
      [ option, limit ] if limit && limit < used
    end
  end

  # The plans a downgrade warning is about: not the business's own, and during a trial not Free,
  # which the trial's own list covers (it starts by itself and can't be chosen; #637 review).
  def downgrade_options(business, plans)
    plans.reject { _1 == business.plan || (business.billing_status == "trialing" && _1 == free_plan) }
  end

  # The plan a business moves to when nothing else applies (BIL-05), looked up once a request.
  def free_plan = @free_plan ||= Plan.default!

  # #579: the smaller plans that would change the team, with what each would do, for the warning
  # before a downgrade on Settings → Plan. Each plan's team size with the business's overrides on
  # top, as Entitlements resolves it.
  def team_downgrades(business, plans)
    entitlements = business.entitlements
    used = entitlements.used(:team_members)
    downgrade_options(business, plans).filter_map do |option|
      limit = entitlements.limit(:team_members, plan: option)
      [ option, TeamLimit.new(business, limit:).preview ] if limit && limit < used
    end
  end

  # #579: what a smaller team size would do on the day it applies (TeamLimit#preview), in words:
  # invitations withdrawn, then the most recently joined deactivated, never an Owner.
  # choose: :summary when the owner picks who stays on the downgrade summary (#622), :team when
  # only deactivating others first can (a trial ending).
  def team_reduction_sentence(outcome, choose: :team)
    parts = []
    parts << "#{pluralize(outcome.withdraw.size, "pending invitation")} (#{outcome.withdraw.map(&:email).to_sentence}) would be withdrawn" if outcome.withdraw.any?
    parts << "#{outcome.deactivate.map { _1.user.full_name }.to_sentence} would be deactivated, as the most recently joined" if outcome.deactivate.any?
    sentence = parts.any? ? "On that day #{parts.join(", and ")}#{"; their open visits would be left unassigned" if outcome.deactivate.any?}." : ""
    sentence += " Owners are never deactivated, so new quotes and visits would wait until there's room." if outcome.still_over
    if outcome.deactivate.any?
      sentence += choose == :summary ? " You choose who stays when you switch." : " To choose who stays, deactivate others on the Team page first."
    end
    sentence.strip
  end

  # #616: what a trial's end changes, Pro against Free (Billing::PlanChanges), for the trial
  # emails, the banner and Settings → Plan.
  # Memoized per request; usage: false (the banner) counts nothing.
  def trial_changes(business, usage: true)
    (@trial_changes ||= {})[[ business.id, usage ]] ||= Billing::PlanChanges.new(from: business.trial_plan || business.plan, to: free_plan, business:, usage:)
  end

  # #616 (from #484): what changes moving to a smaller plan, one line per limit that gets smaller
  # and per feature that goes, with the business's own numbers (clients served this month, team,
  # photos and attachments, active automations), then that nothing is deleted. tense: :ahead (a
  # trial's last days: "would") or :done (the moved-to-Free email: what changed). except: limit and
  # feature keys another list already covers (#622's downgrade sections), which also says that
  # nothing was deleted (nothing_deleted: false).
  def plan_change_lines(changes, tense: :ahead, except: [], nothing_deleted: true)
    done = tense == :done
    lines = changes.limits.reject { except.include?(_1.key) }.map { plan_limit_change(changes, _1, done:) }
    lines += changes.features.reject { except.include?(_1.key) }.map { plan_feature_change(changes, _1, done:) }
    return lines unless nothing_deleted

    lines << (done ? "Nothing has been deleted: your clients, quotes, jobs, invoices, photos and attachments are all still there." :
                     "Nothing is deleted: your clients, quotes, jobs, invoices, photos and attachments all stay.")
  end

  # Round 2 (owner, 2026-12-14): only the changes that touch this business: a limit it's at (clients)
  # or over (the rest), and a feature it uses (automations it has on). Features it doesn't use and
  # limits it's under aren't listed; with none, nothing is said.
  AffectingChanges = Data.define(:changes, :limits, :features) do
    def method_missing(name, ...) = changes.respond_to?(name) ? changes.public_send(name, ...) : super
    def respond_to_missing?(name, include_private = false) = changes.respond_to?(name, include_private) || super
    def any? = limits.any? || features.any?
  end

  def plan_changes_that_affect(changes)
    limits = changes.limits.select { _1.key == "clients_served" ? _1.at_or_over? : _1.over? }
    features = changes.features.select { _1.used.to_i.positive? || (_1.key == "locations" && changes.business&.multiple_locations?) }
    AffectingChanges.new(changes:, limits:, features:)
  end

  # #616: the same changes in one sentence, for the banner in a trial's last days:
  # "On Free: 10 clients a month, 2 people and 1 GB of photos and attachments. Automations, … turn
  # off, and “Powered by Shadetree” returns."
  def plan_change_summary(changes)
    parts = []
    parts << "On #{changes.to.name}: #{changes.limits.map { plan_limit_short(_1.key, _1.to) }.to_sentence}." if changes.limits.any?
    parts << plan_features_sentence(changes) if changes.features.any?
    parts.join(" ")
  end

  # #616: how each feature that goes is said: [ahead, done]. One not listed gets a general sentence.
  PLAN_FEATURE_LOSSES = {
    "remove_powered_by" => [ "“Powered by Shadetree” returns on your client pages and emails.",
                             "“Powered by Shadetree” is back on your client pages and emails." ],
    "message_templates" => [ "Editable message templates turn off. Messages you've already edited still send as you wrote them.",
                             "Editable message templates are off. Messages you'd already edited still send as you wrote them." ],
    "sms" => [ "Text messages turn off. Clients get emails only, and the texts already sent stay readable.",
               "Text messages are off. Clients get emails only, and the texts already sent stay readable." ],
    "custom_roles" => [ "Custom roles turn off. People who have one keep it, but nobody new can be given one, and anyone invited with one who hasn't joined yet joins as a Technician.",
                        "Custom roles are off. People who have one keep it, but nobody new can be given one, and anyone invited with one who hasn't joined yet joins as a Technician." ]
  }.freeze

  # The words for a feature in a list of what goes ("automations", "“Powered by Shadetree” returns").
  def plan_feature_name(key) = key == "remove_powered_by" ? nil : Plan::FEATURES.fetch(key).downcase_first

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

  private

  # "Clients served a month: unlimited on Pro, 10 on Free. You've served 4 this month."
  def plan_limit_change(changes, change, done:)
    from, to = changes.from.name, changes.to.name
    label = Plan::LIMITS.fetch(change.key)
    before, after = plan_limit_label(change.key, change.from).downcase_first, plan_limit_label(change.key, change.to).downcase_first
    head = done ? "#{label}: #{after} on #{to}, down from #{before} on #{from}." : "#{label}: #{before} on #{from}, #{after} on #{to}."
    return head if change.used.nil?

    used = change.used
    detail = case change.key
    when "clients_served"
      entitlements = changes.entitlements
      waits = " New clients #{done ? "wait" : "would wait"} until #{l(entitlements.period.resets_on)}; the ones you've served keep working." if change.at_or_over?
      if done || entitlements.period.range.cover?(changes.business.trial_ends_at)
        "You've served #{used} this month.#{waits}"
      else
        "You've served #{used} this month; #{to} counts each month from the 1st."
      end
    when "team_members"
      if used == 1 then "It's just you so far."
      elsif done
        "You have #{used}, counting you and pending invitations.#{" New quotes and visits wait until there's room." if change.over?}"
      elsif change.over?
        "You have #{used}, counting you and pending invitations. #{team_reduction_sentence(TeamLimit.new(changes.business, limit: change.to).preview)}"
      else
        "You have #{used}, counting you and pending invitations.#{" There'd be no room to invite more." if used == change.to}"
      end
    when "storage_bytes"
      if used.zero? then "You haven't added any yet."
      else "You use #{StorageUsage.size(used)}.#{" New ones #{done ? "can't" : "couldn't"} be added until there's room for them." if change.at_or_over?}"
      end
    else
      "You have #{number_with_delimiter(used)}."
    end
    "#{head} #{detail}"
  end

  def plan_feature_change(changes, feature, done:)
    if feature.key == "automations"
      count = feature.used.to_i
      if count.zero?
        done ? "Automations are off. You hadn't turned any on." : "Automations turn off. You haven't turned any on."
      else
        which = "your #{pluralize(count, "active automation")}"
        done ? "Automations are off: #{which} won't run until you choose a plan with them. Nothing that came due meanwhile is sent later." :
               "Automations turn off: #{which} would stop running until you choose a plan with them. Nothing that comes due meanwhile is sent later."
      end
    elsif (words = PLAN_FEATURE_LOSSES[feature.key])
      done ? words.last : words.first
    else
      "#{Plan::FEATURES.fetch(feature.key)}: not included on #{changes.to.name}."
    end
  end

  # "10 clients a month", "2 people", "1 GB of photos and attachments".
  def plan_limit_short(key, limit)
    case key
    when "clients_served" then "#{number_with_delimiter(limit)} #{"client".pluralize(limit)} a month"
    when "team_members" then pluralize(limit, "person")
    when "storage_bytes" then "#{plan_limit_label(key, limit)} of photos and attachments"
    when "texts" then "#{number_with_delimiter(limit)} #{"text".pluralize(limit)} a month"
    when "active_automations" then limit.zero? ? "no automations" : pluralize(limit, "active automation")
    else "#{Plan::LIMITS.fetch(key).downcase_first}: #{plan_limit_label(key, limit).downcase_first}"
    end
  end

  # "Automations, editable message templates and custom roles turn off, and “Powered by Shadetree” returns."
  def plan_features_sentence(changes)
    off = changes.features.filter_map { plan_feature_name(_1.key) }
    returns = changes.lost?("remove_powered_by")
    off_text = ("#{off.to_sentence.upcase_first} #{off.one? ? "turns" : "turn"} off" if off.any?)
    returns_text = "“Powered by Shadetree” returns"
    sentence = if off_text && returns then "#{off_text}, and #{returns_text}"
    else off_text || returns_text
    end
    "#{sentence}."
  end

  # #617: the mid-trial email's "so far", one line per figure the workflow has (#621).
  def trial_activity_lines(activity)
    activity.map do |key, count|
      case key
      when :quotes_sent then "#{pluralize(count, "quote")} sent"
      when :quotes_approved then "#{pluralize(count, "quote")} approved"
      when :jobs then pluralize(count, "job")
      when :invoices_sent then "#{pluralize(count, "invoice")} sent"
      when :payments then "#{pluralize(count, "payment")} recorded"
      end
    end
  end

  # #617: the feature the mid-trial email suggests: [heading, sentence, button, path name].
  TRIAL_FEATURE_TIPS = {
    "automations" => [ "Let Shadetree follow up for you", "Automations send your messages at the right moment, like a reminder when an invoice becomes overdue, or a thank-you when a payment comes in.",
                       "Try automations", :admin_automations_url ],
    "message_templates" => [ "Make the emails sound like you", "Change the wording of the emails your clients get, and every email after that uses your words.",
                             "Edit your messages", :admin_message_templates_url ],
    "custom_roles" => [ "Give each person the access they need", "Custom roles let you choose what someone can see and do, like an office manager who handles invoices but not settings.",
                        "Set up a role", :admin_roles_url ],
    "remove_powered_by" => [ "Your brand, not ours", "During the trial your client pages and emails don't say “Powered by Shadetree”. Add your logo and colour so they look like yours.",
                             "Set up your branding", :edit_admin_business_url ]
  }.freeze

  def trial_feature_tip(key, business)
    heading, text, button, route = TRIAL_FEATURE_TIPS.fetch(key)
    url = route == :edit_admin_business_url ? edit_admin_business_url(tab: "branding", business: business.uid) : public_send(route, business: business.uid)
    [ heading, text, button, url ]
  end
end
