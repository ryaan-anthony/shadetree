# #614: the funnel's milestones, set once per business by the code that reaches them, and the
# analytics event each sends the first time (MKT-04). The operator console's funnel
# (Ops::FunnelReport) reads the timestamps, so it never depends on analytics.
#
#   Funnel.reached!(business, :quote_approved)       # inside the approval's transaction
#   Funnel.paid!(business, plan:, interval:)         # Billing::SubscriptionSync, once it's active
#   Funnel.moved_to_free!(business, reason:)         # Billing::PlanResolver
#
# Each timestamp is set with one conditional UPDATE (WHERE it's still empty), so two requests at
# once set it once and only the one that set it sends the event. The event waits for the
# transaction to commit: a change that's rolled back sets nothing and sends nothing.
#
# Activation is "First Client Served" (owner, 2026-12-09: quotes are optional, #621): a quote
# approved, a visit scheduled or an invoice sent, whichever comes first.
module Funnel
  Milestone = Data.define(:column, :event)

  MILESTONES = {
    quote_approved: Milestone.new(column: :first_quote_approved_at, event: "First Quote Approved"),
    visit_scheduled: Milestone.new(column: :first_visit_scheduled_at, event: "First Job Scheduled"),
    invoice_sent: Milestone.new(column: :first_invoice_sent_at, event: nil),
    payment_recorded: Milestone.new(column: :first_payment_recorded_at, event: "First Payment Recorded")
  }.freeze

  # The milestones that mean a client was served (activation).
  SERVED_BY = %i[quote_approved visit_scheduled invoice_sent].freeze

  # Paid within this long after the trial ended: Stripe charges a card added during the trial
  # at its end, and the webhook can arrive a little later, so that's still "during".
  AT_TRIAL_END = 1.day
  # Paid within this long after the trial ended still counts as trial-to-paid ("after").
  AFTER_TRIAL = 14.days

  module_function

  # Records the milestone for the business if it's the first; true when it was. #618: work for a
  # test client (the member trying it on themselves) is never a milestone: activation is the first
  # real client served (chosen by Claude, 2026-12-09). Their tries send "Test Sent" instead.
  def reached!(business, milestone, client: nil, at: Time.current)
    return false if client&.test_client?

    step = MILESTONES.fetch(milestone)
    return false unless first!(business, step.column, at)

    track_after_commit(step.event) if step.event
    if SERVED_BY.include?(milestone) && first!(business, :first_client_served_at, at)
      # #618: with the workflow the business had then (Requests and Quotes on or off, #621).
      track_after_commit("First Client Served", via: milestone, workflow: business.workflow_key)
    end
    true
  end

  # #618: a test quote or invoice went out for the first time (each one, so tries can be counted).
  def test_sent!(kind)
    track_after_commit("Test Sent", kind:)
  end

  # The business's subscription is paid for the first time (BIL-04: Stripe's status is active, so
  # the first charge went through; a card added during the trial isn't paid until Stripe charges
  # it at the trial's end; owner, 2026-12-09). Only the first counts; the event says whether it
  # came during the trial (or as it ended), soon after it, or without one.
  def paid!(business, plan:, interval:, at: Time.current)
    return false unless first!(business, :subscribed_at, at)

    track_after_commit("Plan Subscribed", plan: plan&.key, cycle: interval, trial: trial_phase(business, at))
    true
  end

  # The business moved to Free from a paid plan (each time it happens; PlanResolver only calls
  # this when the plan actually changes), with Billing::LAPSES' key as the reason.
  def moved_to_free!(_business, reason:)
    track_after_commit("Moved to Free", reason: reason || "other")
  end

  def trial_phase(business, at)
    ends = business.trial_ends_at
    return "none" unless business.trial_plan_id && ends

    if at <= ends + AT_TRIAL_END then "during"
    elsif at <= ends + AFTER_TRIAL then "after"
    else "none"
    end
  end

  # Fills each milestone from the records that show it, for businesses that reached it before #614
  # recorded it: an empty one, or one set later than the records show (reached again after the
  # deploy, before this ran). Sends no events; running it again changes nothing. Raw SQL over
  # every business (`bin/rails funnel:backfill`). Returns { column => businesses changed }.
  FIRSTS = {
    first_quote_approved_at: "SELECT quote_responses.business_id, MIN(quote_responses.created_at) AS at FROM quote_responses JOIN quotes ON quotes.id = quote_responses.quote_id " \
                             "JOIN clients ON clients.id = quotes.client_id AND NOT clients.test_client " \
                             "WHERE quote_responses.kind = 'approved' AND quote_responses.change_order_id IS NULL GROUP BY quote_responses.business_id",
    first_visit_scheduled_at: "SELECT visit_events.business_id, MIN(visit_events.occurred_at) AS at FROM visit_events JOIN visits ON visits.id = visit_events.visit_id " \
                               "JOIN jobs ON jobs.id = visits.job_id JOIN clients ON clients.id = jobs.client_id AND NOT clients.test_client " \
                               "WHERE visit_events.kind = 'scheduled' GROUP BY visit_events.business_id",
    first_invoice_sent_at: "SELECT invoice_events.business_id, MIN(invoice_events.occurred_at) AS at FROM invoice_events JOIN invoices ON invoices.id = invoice_events.invoice_id " \
                            "JOIN clients ON clients.id = invoices.client_id AND NOT clients.test_client " \
                            "WHERE invoice_events.kind = 'sent' GROUP BY invoice_events.business_id",
    first_payment_recorded_at: "SELECT payments.business_id, MIN(payments.created_at) AS at FROM payments JOIN invoices ON invoices.id = payments.invoice_id " \
                                "JOIN clients ON clients.id = invoices.client_id AND NOT clients.test_client GROUP BY payments.business_id",
    # Paid: the first charge on Shadetree's subscription (only charges over zero are recorded).
    subscribed_at: "SELECT business_id, MIN(occurred_at) AS at FROM billing_events WHERE kind = 'payment_succeeded' GROUP BY business_id"
  }.freeze
  SERVED = "LEAST(first_client_served_at, first_quote_approved_at, first_visit_scheduled_at, first_invoice_sent_at)".freeze
  # Fixed statements (no input reaches them), client served last: the first of the three.
  BACKFILL = FIRSTS.to_h { |column, firsts|
    [ column, "UPDATE businesses SET #{column} = firsts.at FROM (#{firsts}) firsts WHERE firsts.business_id = businesses.id " \
                "AND (businesses.#{column} IS NULL OR firsts.at < businesses.#{column})" ]
  }.merge(first_client_served_at: "UPDATE businesses SET first_client_served_at = #{SERVED} " \
                                  "WHERE #{SERVED} IS DISTINCT FROM first_client_served_at").freeze

  def backfill!
    Tenancy.across_businesses(reason: "funnel backfill from every business's records (#614)") do
      BACKFILL.transform_values { Business.connection.exec_update(_1) }
    end
  end

  def first!(business, column, at)
    Business.where(id: business.id, column => nil).update_all(column => at) == 1
  end

  # The event and its properties are checked now, so a mistake fails here, before the change is
  # saved, rather than in a callback after it was.
  def track_after_commit(event, **props)
    props = Analytics.checked_props(event, props)
    ActiveRecord.after_all_transactions_commit { Analytics.track(event, props:) }
  end
end
