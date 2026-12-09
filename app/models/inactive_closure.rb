# BIL-07 (#626): a Free business nobody has used for 6 months is closed, with 30 days' notice.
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
#   Every Owner is emailed each time.
# - Activity at any point calls it off (a member opening the app does at once, BusinessContext;
#   a payment at the next hourly check) and the Owners are told it stays open. On the date, the
#   business is deleted the way an operator's deletion is (BusinessDeletion) and the Owners get
#   a last email. Their own accounts stay.
#
# InactiveBusinessesJob runs check! for each business that may be due, every hour; running it
# again changes nothing (each step records itself before its email goes).
module InactiveClosure
  INACTIVE_FOR = 6.months
  NOTICE = 30.days
  REMINDER_DAYS = [ 7, 1 ].freeze
  HOUR = 9
  POSTPONE_BY = 30.days

  # The latest of the moments the 6 months can't start before. Postgres's GREATEST skips NULLs.
  LAST_ACTIVITY_SQL = <<~SQL.squish.freeze
    GREATEST(businesses.created_at, businesses.inactivity_counted_from, businesses.trial_ends_at, businesses.comp_ends_at,
      (SELECT MAX(bu.last_active_at) FROM business_users bu WHERE bu.business_id = businesses.id),
      (SELECT MAX(p.created_at) FROM payments p WHERE p.business_id = businesses.id),
      (SELECT MAX(COALESCE(s.ended_at, s.updated_at)) FROM subscriptions s WHERE s.business_id = businesses.id))
  SQL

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

    # When the notice is due: HOUR on the business's clock, the first one at or after the 6
    # months are up.
    def notice_due_at(business, last_activity: last_activity_at(business))
      mark = (last_activity + INACTIVE_FOR).in_time_zone(business.time_zone)
      at = business.local_time(mark.to_date, "#{HOUR}:00")
      at < mark ? business.local_time(mark.to_date + 1, "#{HOUR}:00") : at
    end

    # HOUR on the local date N days before the closing date.
    def reminder_due_at(business, days)
      date = business.inactivity_closes_at.in_time_zone(business.time_zone).to_date - days
      business.local_time(date, "#{HOUR}:00")
    end

    def closes_on(business) = business.inactivity_closes_at&.in_time_zone(business.time_zone)&.to_date

    # One business, under its lock: call it off, remind, close, or give notice, whichever is due.
    def check!(business, at: Time.current)
      emails = []
      closed = false
      business.with_lock do
        if scheduled?(business)
          if !eligible?(business)
            call_off!(business, at:, action: "business.inactive_closure_cancelled", reason: "No longer a Free business that can be closed")
          elsif last_activity_at(business) > business.inactivity_notice_at
            call_off!(business, at:, action: "business.inactive_closure_kept", reason: "Activity after the notice")
            emails << :kept
          elsif business.inactivity_closes_at <= at
            closed = close!(business)
          elsif (days = reminder_due(business, at))
            business.update_columns(inactivity_reminded_days: days)
            emails << :reminder
          end
        elsif eligible?(business) && (last = last_activity_at(business)) <= at - INACTIVE_FOR && notice_due_at(business, last_activity: last) <= at
          schedule!(business, at:)
          emails << :notice
        end
      end
      return closed if closed

      emails.each { notify_owners(business, _1) }
      emails.first
    end

    # A team member is using the business (BusinessContext): it stays open, now.
    def keep!(business, user:)
      kept = business.with_lock do
        next false unless scheduled?(business)

        call_off!(business, at: Time.current, action: "business.inactive_closure_kept", reason: "#{user.full_name} used the app", user:)
        true
      end
      notify_owners(business, :kept) if kept
      kept
    end

    # Operators (Ops::InactiveClosuresController): 30 days more, reminders again before the new date.
    def postpone!(business, operator:, reason:, request: nil)
      business.with_lock do
        raise ArgumentError, "not scheduled" unless scheduled?(business)

        business.update_columns(inactivity_closes_at: business.inactivity_closes_at + POSTPONE_BY, inactivity_reminded_days: nil, updated_at: Time.current)
        AuditEntry.record!(operator:, action: "business.inactive_closure_postponed", business:, reason:, request:, closes_on: closes_on(business).iso8601)
      end
    end

    # Operators: the business stays, and its 6 months start again from today.
    def cancel!(business, operator:, reason:, request: nil)
      business.with_lock do
        raise ArgumentError, "not scheduled" unless scheduled?(business)

        call_off!(business, at: Time.current, action: "business.inactive_closure_cancelled", reason:, operator:, request:)
      end
      notify_owners(business, :kept)
    end

    private

    def reminder_due(business, at)
      days = REMINDER_DAYS.select { reminder_due_at(business, _1) <= at }.min or return
      days unless business.inactivity_reminded_days && business.inactivity_reminded_days <= days
    end

    def schedule!(business, at:)
      date = at.in_time_zone(business.time_zone).to_date + NOTICE.in_days.to_i
      business.update_columns(inactivity_notice_at: at, inactivity_closes_at: business.local_time(date, "#{HOUR}:00"),
                              inactivity_reminded_days: nil, updated_at: at)
      system_audit("business.inactive_closure_scheduled", business, closes_on: closes_on(business).iso8601)
    end

    def call_off!(business, at:, action:, reason:, operator: nil, user: nil, request: nil)
      closes = closes_on(business)
      business.update_columns(inactivity_notice_at: nil, inactivity_closes_at: nil, inactivity_reminded_days: nil,
                              inactivity_counted_from: at, updated_at: at)
      if operator
        AuditEntry.record!(operator:, action:, business:, reason:, request:, closes_on: closes.iso8601)
      else
        system_audit(action, business, reason:, user:, closes_on: closes.iso8601)
      end
    end

    # Deleted with all its data and files, as an operator's deletion is; the Owners get a last
    # email (plain values: the business is gone by then).
    def close!(business)
      owners = owner_users(business).map { { email: _1.email, first_name: _1.first_name } }
      Billing.cancel_subscriptions!(business)
      blob_ids = BusinessDeletion.run!(business)
      system_audit("business.closed_inactive", business, user: business.owner)
      ActiveRecord.after_all_transactions_commit do
        owners.each { InactiveClosureMailer.with(**_1, business_name: business.name).closed.deliver_later }
        PurgeDeletedFilesJob.perform_later(blob_ids) if blob_ids.any?
      end
      true
    end

    def system_audit(action, business, user: nil, **data)
      AuditEntry.record!(operator: nil, operator_email: "system", action:, business:, user:, **data)
    end

    def owner_users(business) = business.business_users.active.owners.includes(:user).map(&:user).reject(&:deleted?)

    def notify_owners(business, kind)
      closes_on = kind == :kept ? nil : closes_on(business)
      owner_users(business).each { InactiveClosureMailer.with(business:, user: _1, closes_on:).public_send(kind).deliver_later }
    end
  end
end
