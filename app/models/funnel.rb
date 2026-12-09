# #614: the funnel's milestones, set once per business by the code that reaches them, and the
# analytics event each sends the first time (MKT-04). The operator console's funnel
# (Ops::FunnelReport) reads the timestamps, so it never depends on analytics.
#
#   Funnel.reached!(business, :quote_approved)       # inside the approval's transaction
#   Funnel.subscribed!(business, plan:, interval:)   # Billing::SubscriptionSync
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

  # A subscription that starts within this long after the trial ended still counts as trial-to-paid.
  AFTER_TRIAL = 14.days

  module_function

  # Records the milestone for the business if it's the first; true when it was.
  def reached!(business, milestone, at: Time.current)
    step = MILESTONES.fetch(milestone)
    return false unless first!(business, step.column, at)

    track_after_commit(step.event) if step.event
    track_after_commit("First Client Served", via: milestone) if SERVED_BY.include?(milestone) && first!(business, :first_client_served_at, at)
    true
  end

  # A paid subscription went live (BIL-04). Only the business's first counts for the funnel; the
  # event says whether it came during the trial, soon after it, or without one. Call before the
  # plan is worked out again, while billing_status still says whether the trial is running.
  def subscribed!(business, plan:, interval:, at: Time.current)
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
    if business.billing_status == "trialing" then "during"
    elsif business.trial_plan_id && ends && ends <= at && ends > at - AFTER_TRIAL then "after"
    else "none"
    end
  end

  # Fills each empty milestone from the records that show it (businesses that reached it before
  # #614 recorded it). Sends no events; only fills what's empty, so running it again changes
  # nothing. Raw SQL over every business, for the funnel's counts only (`bin/rails funnel:backfill`).
  # Returns { column => businesses filled }.
  FIRSTS = {
    first_quote_approved_at: "SELECT business_id, MIN(created_at) AS at FROM quote_responses WHERE kind = 'approved' AND change_order_id IS NULL GROUP BY business_id",
    first_visit_scheduled_at: "SELECT business_id, MIN(occurred_at) AS at FROM visit_events WHERE kind = 'scheduled' GROUP BY business_id",
    first_invoice_sent_at: "SELECT business_id, MIN(occurred_at) AS at FROM invoice_events WHERE kind = 'sent' GROUP BY business_id",
    first_payment_recorded_at: "SELECT business_id, MIN(created_at) AS at FROM payments GROUP BY business_id",
    subscribed_at: "SELECT business_id, MIN(occurred_at) AS at FROM billing_events WHERE kind = 'subscribed' GROUP BY business_id"
  }.freeze
  # Fixed statements (no input reaches them), client served last: the first of the three.
  BACKFILL = FIRSTS.to_h { |column, firsts|
    [ column, "UPDATE businesses SET #{column} = firsts.at FROM (#{firsts}) firsts WHERE firsts.business_id = businesses.id AND businesses.#{column} IS NULL" ]
  }.merge(first_client_served_at: "UPDATE businesses SET first_client_served_at = LEAST(first_quote_approved_at, first_visit_scheduled_at, first_invoice_sent_at) " \
                                  "WHERE first_client_served_at IS NULL AND COALESCE(first_quote_approved_at, first_visit_scheduled_at, first_invoice_sent_at) IS NOT NULL").freeze

  def backfill!
    BACKFILL.transform_values { Business.connection.exec_update(_1) }
  end

  def first!(business, column, at)
    Business.where(id: business.id, column => nil).update_all(column => at) == 1
  end

  def track_after_commit(event, **props)
    ActiveRecord.after_all_transactions_commit { Analytics.track(event, props:) }
  end
end
