# BIL-08 (#626): a Free business nobody has used for 6 months is closed, with 30 days' notice.
#
# - Activity: a team member using the app (business_users.last_active_at, written as they use
#   it; an operator viewing as a member doesn't count) or a client's payment. Emails going out on
#   their own don't count. The 6 months start no earlier than the business's creation, its move to
#   Free (inactivity_counted_from, set by Billing::PlanResolver; a trial, comp or subscription that
#   ended before that column existed counts too) or a closure being called off.
# - Who: businesses on Free (billing status "free": not trialing, paying, past due or comped),
#   open, not suspended, not held for an operator's check (#580), not already being deleted by an
#   operator, and without per-business limits or features an operator set (a comp too).
# - When: the notice goes out at HOUR on the business's own clock, the first one after the 6
#   months are up; the business closes at HOUR on the local date NOTICE later, with reminders at
#   HOUR on the local dates REMINDER_DAYS before (as trial reminders do, Billing::TrialReminders).
#   Every Owner is emailed each time. A business never closes sooner than FINAL_NOTICE after its
#   last reminder went: if that reminder goes late (the job stopped for a while), the date moves
#   to the first HOUR at least LATE_FINAL_NOTICE away.
# - Each step is recorded and its emails queued in one transaction, so a step whose email
#   couldn't be queued isn't recorded and is tried again at the next check. The emails wait
#   MAIL_DELAY, and are skipped if by then the step isn't recorded or the date has moved.
# - Activity at any point calls it off (a member opening the app does at once, BusinessContext;
#   a payment at the next hourly check) and the Owners are told it stays open. On the date, the
#   business is marked as closing under its lock; then, outside it, activity is checked once
#   more, Stripe is told (subscriptions, payment account) and it's deleted the way an operator's
#   deletion is (BusinessDeletion). The Owners get a last email; their own accounts stay.
#
# InactiveBusinessesJob runs check! for each business that may be due, every hour; running it
# again changes nothing.
module InactiveClosure
  INACTIVE_FOR = 6.months
  NOTICE_DAYS = 30
  REMINDER_DAYS = [ 7, 1 ].freeze
  HOUR = 9
  POSTPONE_DAYS = 30
  FINAL_NOTICE = 20.hours # the least time between the last reminder and closing ("the day before", sent from 9 am)
  LATE_FINAL_NOTICE = 24.hours # a late last reminder gives a full day: the date moves to the first HOUR after this
  MAIL_DELAY = 1.minute

  # The latest of the moments the 6 months can't start before. Postgres's GREATEST skips NULLs.
  LAST_ACTIVITY_SQL = <<~SQL.squish.freeze
    GREATEST(businesses.created_at, businesses.inactivity_counted_from, businesses.trial_ends_at, businesses.comp_ends_at,
      (SELECT MAX(bu.last_active_at) FROM business_users bu WHERE bu.business_id = businesses.id),
      (SELECT MAX(p.created_at) FROM payments p WHERE p.business_id = businesses.id),
      (SELECT MAX(COALESCE(s.ended_at, s.updated_at)) FROM subscriptions s WHERE s.business_id = businesses.id))
  SQL

  # An operator's postpone or cancel found the closure gone (called off) or already under way.
  class NotScheduled < StandardError; end

  class << self
    def eligible_scope
      Business.where(billing_status: "free", active: true, suspended_at: nil, deletion_due_at: nil, send_review_requested_at: nil)
              .where(plan_id: Plan.where(default: true).select(:id)).where("businesses.plan_overrides = '{}'::jsonb")
    end

    def eligible?(business) = eligible_scope.exists?(business.id)

    def last_activity_at(business)
      Business.where(id: business.id).pick(Arel.sql(LAST_ACTIVITY_SQL))
    end

    # Businesses the hourly check looks at: every scheduled closure, and every business that may
    # be due a notice (the hour on its own clock is worked out for each).
    def due_ids(at: Time.current)
      scheduled = Business.where.not(inactivity_closes_at: nil).pluck(:id)
      candidates = eligible_scope.where(inactivity_closes_at: nil).where("#{LAST_ACTIVITY_SQL} <= ?", at - INACTIVE_FOR).pluck(:id)
      (scheduled + candidates).uniq
    end

    def scheduled?(business) = business.inactivity_closes_at.present?
    def closing?(business) = business.inactivity_closing_at.present?

    # The first HOUR on the business's clock at or after a moment.
    def next_hour_from(business, time)
      local = time.in_time_zone(business.time_zone)
      at = business.local_time(local.to_date, "#{HOUR}:00")
      at < local ? business.local_time(local.to_date + 1, "#{HOUR}:00") : at
    end

    # When the notice is due: the first HOUR once the 6 months are up.
    def notice_due_at(business, last_activity: last_activity_at(business))
      next_hour_from(business, last_activity + INACTIVE_FOR)
    end

    # HOUR on the local date N days before the closing date.
    def reminder_due_at(business, days)
      business.local_time(closes_on(business) - days, "#{HOUR}:00")
    end

    def closes_on(business) = business.inactivity_closes_at&.in_time_zone(business.time_zone)&.to_date

    # One business: call it off, remind, close, or give notice, whichever is due. Returns the
    # step taken (:notice, :reminder, :kept, :called_off, :closed) or nil.
    def check!(business, at: Time.current)
      step = business.with_lock { decide!(business, at) }
      case step
      when :kept then notify_owners(business, :kept)
      when :closing then return finish_closing!(business)
      end
      step
    rescue ActiveRecord::RecordNotFound
      nil # deleted meanwhile (an overlapping run closed it)
    end

    # A team member is using the business (BusinessContext): it stays open, now. Not once its
    # closing has started (the date has passed and every email has gone).
    def keep!(business, user:)
      kept = business.with_lock do
        next false unless scheduled?(business) && !closing?(business)

        call_off!(business, at: Time.current, action: "business.inactive_closure_kept", reason: "#{user.full_name} used the app", user:)
        true
      end
      notify_owners(business, :kept) if kept
      kept
    rescue ActiveRecord::RecordNotFound
      false
    end

    # Operators (Ops::InactiveClosuresController): 30 days more (on the business's clock), with
    # the reminders again before the new date.
    def postpone!(business, operator:, reason:, request: nil)
      business.with_lock do
        raise NotScheduled unless scheduled?(business) && !closing?(business)

        business.update_columns(inactivity_closes_at: business.local_time(closes_on(business) + POSTPONE_DAYS, "#{HOUR}:00"),
                                inactivity_reminded_days: nil, inactivity_reminded_at: nil, updated_at: Time.current)
        AuditEntry.record!(operator:, action: "business.inactive_closure_postponed", business:, reason:, request:, closes_on: closes_on(business).iso8601)
      end
    end

    # Operators: the business stays, and its 6 months start again from today.
    def cancel!(business, operator:, reason:, request: nil)
      business.with_lock do
        raise NotScheduled unless scheduled?(business) && !closing?(business)

        call_off!(business, at: Time.current, action: "business.inactive_closure_cancelled", reason:, operator:, request:)
      end
      notify_owners(business, :kept)
    end

    private

    # Under the business's lock.
    def decide!(business, at)
      unless scheduled?(business)
        return unless eligible?(business) && (last = last_activity_at(business)) <= at - INACTIVE_FOR && notice_due_at(business, last_activity: last) <= at

        return schedule!(business, at:)
      end
      return :closing if closing?(business) # a closing that didn't finish: try again

      if !eligible?(business)
        call_off!(business, at:, action: "business.inactive_closure_cancelled", reason: "No longer a Free business that can be closed")
        :called_off
      elsif last_activity_at(business) > business.inactivity_notice_at
        call_off!(business, at:, action: "business.inactive_closure_kept", reason: "Activity after the notice")
        :kept
      elsif (days = reminder_due(business, at))
        remind!(business, days, at:)
      elsif business.inactivity_closes_at <= at && final_reminder_long_enough?(business)
        business.update_columns(inactivity_closing_at: at, updated_at: at)
        :closing
      end
    end

    # The smallest reminder now due and not yet sent: when the check missed the 7-day one's
    # window and the 1-day one is due too, only the 1-day one goes.
    def reminder_due(business, at)
      days = REMINDER_DAYS.select { reminder_due_at(business, _1) <= at }.min or return
      days unless business.inactivity_reminded_days && business.inactivity_reminded_days <= days
    end

    def final_reminder_long_enough?(business)
      business.inactivity_reminded_days == REMINDER_DAYS.min && business.inactivity_reminded_at &&
        business.inactivity_reminded_at <= business.inactivity_closes_at - FINAL_NOTICE
    end

    def schedule!(business, at:)
      closes_at = business.local_time(at.in_time_zone(business.time_zone).to_date + NOTICE_DAYS, "#{HOUR}:00")
      business.update_columns(inactivity_notice_at: at, inactivity_closes_at: closes_at, inactivity_reminded_days: nil,
                              inactivity_reminded_at: nil, updated_at: at)
      enqueue_now(business, :notice)
      system_audit("business.inactive_closure_scheduled", business, closes_on: closes_on(business).iso8601)
      :notice
    end

    # The last reminder never goes less than FINAL_NOTICE before the closing: if it's late, the
    # date moves.
    def remind!(business, days, at:)
      changes = { inactivity_reminded_days: days, inactivity_reminded_at: at, updated_at: at }
      if days == REMINDER_DAYS.min && business.inactivity_closes_at < at + FINAL_NOTICE
        changes[:inactivity_closes_at] = next_hour_from(business, at + LATE_FINAL_NOTICE)
        system_audit("business.inactive_closure_postponed", business, reason: "The last reminder went late, so the date moved",
                     closes_on: changes[:inactivity_closes_at].in_time_zone(business.time_zone).to_date.iso8601)
      end
      business.update_columns(**changes)
      enqueue_now(business, :reminder)
      :reminder
    end

    def call_off!(business, at:, action:, reason:, operator: nil, user: nil, request: nil)
      closes = closes_on(business)
      business.update_columns(inactivity_notice_at: nil, inactivity_closes_at: nil, inactivity_reminded_days: nil,
                              inactivity_reminded_at: nil, inactivity_closing_at: nil, inactivity_counted_from: at, updated_at: at)
      if operator
        AuditEntry.record!(operator:, action:, business:, reason:, request:, closes_on: closes.iso8601)
      else
        system_audit(action, business, reason:, user:, closes_on: closes.iso8601)
      end
    end

    # Outside the lock (Stripe can be slow, and what it has done can't be rolled back): one last
    # look for activity, then billing and the payment account are released and every row and
    # file goes, as an operator's deletion does (DeleteScheduledBusinessesJob). If Stripe fails,
    # nothing is deleted and the next check tries again.
    def finish_closing!(business)
      business.reload
      if !eligible?(business) || last_activity_at(business) > business.inactivity_notice_at
        return business.with_lock do
          next unless closing?(business)

          call_off!(business, at: Time.current, action: "business.inactive_closure_kept", reason: "Activity before the closing finished")
          :kept
        end&.tap { notify_owners(business, :kept) }
      end

      owners = owner_users(business).map { { email: _1.email, first_name: _1.first_name } }
      Billing.cancel_subscriptions!(business)
      blob_ids = BusinessDeletion.run!(business)
      system_audit("business.closed_inactive", business, user: business.owner)
      owners.each { InactiveClosureMailer.with(**_1, business_name: business.name).closed.deliver_later }
      PurgeDeletedFilesJob.perform_later(blob_ids) if blob_ids.any?
      :closed
    end

    def system_audit(action, business, user: nil, **data)
      AuditEntry.record!(operator: nil, operator_email: "system", action:, business:, user:, **data)
    end

    def owner_users(business) = business.business_users.active.owners.includes(:user).map(&:user).reject(&:deleted?)

    # Queued straight away, inside the step's transaction (Solid Queue has its own database): if
    # queueing fails the step rolls back. The email waits MAIL_DELAY so the step has committed.
    def enqueue_now(business, kind)
      closes_on = closes_on(business)
      owner_users(business).each { InactiveClosureMailer.with(business:, user: _1, closes_on:).public_send(kind).deliver_later(wait: MAIL_DELAY) }
    end

    def notify_owners(business, kind)
      owner_users(business).each { InactiveClosureMailer.with(business:, user: _1, closes_on: nil).public_send(kind).deliver_later }
    end
  end
end
