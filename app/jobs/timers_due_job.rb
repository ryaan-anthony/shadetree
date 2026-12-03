# JOB-11: every 10 minutes, timers left running: a reminder once the day's business hours are over
# (where the visit is), and a stop at 12 hours, marked "Check this time" (TimeTracking).
class TimersDueJob < ApplicationJob
  queue_as :default

  def perform
    ids = Tenancy.across_businesses(reason: "time tracking: which businesses have timers running") do
      TimeEntry.running.distinct.pluck(:business_id)
    end
    Business.where(id: ids).find_each do |business|
      Tenancy.with_business(business) { self.class.run_for(business) }
    rescue StandardError => e
      Rails.error.report(e, context: { business_id: business.id }) # one business's problem doesn't hold up the rest
    end
  end

  def self.run_for(business, now: Time.current)
    TimeEntry.running.includes(:user, visit: :job).find_each do |entry|
      if entry.started_at <= now - TimeTracking::TIMER_LIMIT
        TimeTracking.stop!(entry, by: nil, limit: true)
      elsif entry.reminded_at.nil? && hours_over?(entry, now)
        remind(business, entry)
      end
    rescue TimeTracking::Refused => e
      Rails.error.report(e, context: { time_entry_id: entry.id })
    end
  end

  # The day the timer started has hours set, and the last of them has passed.
  def self.hours_over?(entry, now)
    place = entry.visit.place
    return false unless place.hours.set?

    day = OpeningHours.new(place).day(entry.started_at.in_time_zone(place.time_zone).to_date)
    ends = day.periods.map(&:end).max
    ends.present? && entry.started_at < ends && now >= ends
  end

  def self.remind(business, entry)
    entry.update_columns(reminded_at: Time.current)
    job = entry.visit.job
    NotificationType.deliver("timer_running", business:, subject: entry.visit, to: [ entry.user ], title: "Your timer is still running: #{job.title} (#{job.number})",
                                              body: "Stop it if you've finished, or it stops itself at 12 hours.", path: Rails.application.routes.url_helpers.admin_my_visit_path(entry.visit))
  end
end
