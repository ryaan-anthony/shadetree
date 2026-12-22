# NTF-04: the automation engine.
#
#   Automation.trigger("quote_sent", quote)     # from the core flow (ClientEvent, Job, a daily scan)
#
# Each active rule for the trigger gets one AutomationRun for the record (never two), run now
# or when its delay ends (AutomationRunJob, and AutomationsDueJob as a sweep). Running re-checks
# the conditions and does the actions, each logged. Safeguards: nothing triggers while an
# automation is acting (no loops: the flag is taken when the event is recorded, see ClientEvent
# and Job#complete!), runs wait while a business is suspended (those that came due meanwhile are
# skipped when it's reactivated), and a client never gets the same template twice about one
# document (AutomationDelivery). Runs always go through a job, so a
# failing automation never breaks the request that triggered it.
module Automation
  module_function

  # ClientEvent kinds that are triggers, and their trigger names.
  EVENTS = { "request_received" => "request_received", "quote_sent" => "quote_sent", "quote_viewed" => "quote_viewed",
             "quote_approved" => "quote_approved", "quote_declined" => "quote_declined", "visit_scheduled" => "visit_scheduled",
             "invoice_sent" => "invoice_sent", "payment_recorded" => "payment_received" }.freeze

  # Never raises: an automation going wrong is reported, not passed to whoever triggered it.
  def trigger(trigger, subject)
    return if Current.automation_run || subject.nil?

    business = subject.business
    return unless business.active? && business.entitlements.feature?(:automations)

    Tenancy.with_business(business) do
      return if AutomationRule.paused_triggers(business).include?(trigger) # #621: its stage is switched off

      AutomationRule.active.where(business_id: business.id, trigger:).find_each { start(_1, subject) }
    end
  rescue StandardError => e
    Rails.error.report(e, context: { automation_trigger: trigger, subject: subject&.to_global_id&.to_s })
  end

  MISSED_WHILE_SUSPENDED = "It came due while the business was suspended.".freeze

  # OPS-04 (owner's decision): on reactivation, runs that came due during the suspension are
  # skipped rather than all firing at once, and invoices that fell overdue meanwhile get a skipped
  # run so the hourly sweep doesn't chase them. Later events run as usual.
  def skip_missed_during_suspension(business, since:)
    Tenancy.with_business(business) do
      AutomationRun.where(status: "scheduled", run_at: since..Time.current).find_each do |run|
        run.with_lock do
          next unless run.status == "scheduled"

          run.note!("run", "skipped", MISSED_WHILE_SUSPENDED)
          run.update!(status: "skipped", finished_at: Time.current)
        end
      end
      # Every overdue rule, switched on or not: one turned back on later mustn't chase these.
      fell_due_from = since.in_time_zone(business.time_zone).to_date - 1 # before the sweep reached them
      AutomationRule.where(trigger: "invoice_overdue").find_each do |rule|
        overdue_without_run(rule, business).where(due_on: fell_due_from..).find_each do |invoice|
          AutomationRun.create_or_find_by!(rule:, subject: invoice, round: invoice.reminder_round) do |run|
            run.assign_attributes(rule_name: rule.name, trigger: rule.trigger, run_at: Time.current, status: "skipped", finished_at: Time.current,
                                  log: [ { "action" => "run", "result" => "skipped", "detail" => MISSED_WHILE_SUSPENDED } ])
          end
        end
      end
    end
  end

  # PAY-04: an invoice a refund or lost dispute reopened isn't chased: every overdue rule (on or
  # off, as above) gets a skipped run for it, unless one already ran. Reuses the same "no run
  # yet" rule as overdue_without_run, for this one invoice, whatever its due date.
  def skip_overdue_for(invoice, detail)
    AutomationRun.where(subject: invoice, trigger: "invoice_overdue", status: "scheduled").find_each do |run| # one already waiting
      run.note!("run", "skipped", detail)
      run.update!(status: "skipped", finished_at: Time.current)
    end
    AutomationRule.where(business_id: invoice.business_id, trigger: "invoice_overdue").find_each do |rule|
      next if AutomationRun.exists?(rule:, subject: invoice, round: invoice.reminder_round)

      AutomationRun.create_or_find_by!(rule:, subject: invoice, round: invoice.reminder_round) do |run|
        run.assign_attributes(rule_name: rule.name, trigger: rule.trigger, run_at: Time.current, status: "skipped", finished_at: Time.current,
                              log: [ { "action" => "run", "result" => "skipped", "detail" => detail } ])
      end
    end
  end

  # Invoices an overdue rule would fire for now: fell due after the rule was made, no run yet.
  def overdue_without_run(rule, business)
    # PAY-09: none while a refund on it is under review, and one more each time money is due again.
    Invoice.where(status: %w[sent partially_paid], refund_review_cents: 0, due_on: rule.created_at.in_time_zone(business.time_zone).to_date...business.today)
           .where.not(id: AutomationRun.where(rule:, subject_type: "Invoice").where("automation_runs.round = invoices.reminder_round").select(:subject_id))
  end

  # PAY-09: which asking of an invoice this is; everything else is only ever asked once.
  def round_of(subject) = subject.is_a?(Invoice) ? subject.reminder_round : 0

  UNDER_REVIEW = "A refund on it is waiting for your review.".freeze

  # PAY-09: a refund on an invoice was owed back, and some of the rest is still due: a reminder
  # skipped only because of the review gets its turn again.
  def resume_after_review(invoice)
    skipped = AutomationRun.where(subject: invoice, round: invoice.reminder_round, status: "skipped").any? { |run| run.log.any? { _1["detail"] == UNDER_REVIEW } }
    invoice.update_columns(reminder_round: invoice.reminder_round + 1) if skipped
  end

  # One run of a rule for a record (never two), handed to a job for when its delay ends.
  def start(rule, subject)
    run = AutomationRun.create_with(rule_name: rule.name, trigger: rule.trigger, run_at: Time.current + rule.delay)
                       .create_or_find_by!(rule:, subject:, round: round_of(subject))
    AutomationRunJob.set(wait_until: run.run_at).perform_later(run.id, rule.business_id) if run.previously_new_record?
    run
  end

  # Runs a scheduled run: conditions re-checked, actions done, all logged. Safe to call twice.
  # A run waits (stays scheduled) while its business is suspended. If something unexpected goes
  # wrong the run is marked failed with the error, so it isn't retried forever.
  def perform(run)
    Current.set(automation_run: run) do
      run.with_lock do
        next unless run.status == "scheduled" && run.business.active?

        rule = run.rule
        skip = skip_reason(run, rule)
        if skip
          run.note!("run", "skipped", skip)
          next run.update!(status: "skipped", finished_at: Time.current)
        end

        rule.actions.each { |action| AutomationActions.perform(action, run) }
        failed = run.log.any? { _1["result"] == "failed" }
        run.update!(status: failed ? "failed" : "done", finished_at: Time.current)
      end
    end
  rescue StandardError => e
    Rails.error.report(e, context: { automation_run_id: run.id })
    run.reload
    return unless run.status == "scheduled"

    log = (run.log.is_a?(Array) ? run.log : []) + [ { "action" => "run", "result" => "failed", "detail" => "Something went wrong running this automation." } ]
    run.update_columns(status: "failed", finished_at: Time.current, log:)
  end

  def skip_reason(run, rule)
    return "The automation was deleted." unless rule
    return "#{AutomationRule::OVER_LIMIT}." if rule.paused_over_limit? # #622: skipped, never sent late
    return "The automation is switched off." unless rule.enabled?
    return "Automations aren't included in the plan any more." unless run.business.entitlements.feature?(:automations)
    return "The automation now starts on something else." if run.trigger != rule.trigger
    paused = rule.paused_reason(run.business) and return paused # #621
    return "The record no longer exists." unless run.subject
    invoice = run.subject.is_a?(Payment) ? run.subject.invoice : run.subject
    if invoice.is_a?(Invoice) # PAY-09
      return UNDER_REVIEW if invoice.refund_review?
      return "It's due again on a later date." if run.trigger == "invoice_overdue" && run.round != invoice.reminder_round
    end
    return "The client's details were erased." if AutomationActions.client_erased?(run.subject)
    # #495: staff can mark a declined quote approved; a delayed "declined" run no longer applies.
    return "The quote isn't declined any more." if run.trigger == "quote_declined" && run.subject.is_a?(Quote) && run.subject.status != "declined"

    AutomationConditions.failing(rule.conditions, run.subject)
  end
end
