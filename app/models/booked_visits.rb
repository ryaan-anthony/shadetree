# #584: the booked visits a change to a place's hours, closures or time zone would touch, so the
# owner sees them (count, dates, clients) before saving, and the hours page lists the ones booked
# when the place is closed. A place is the business (its main location) or another location
# (CAT-07). Booked means scheduled and not started, from the place's today on.
#
#   booked = BookedVisits.new(location)
#   booked.closure(closure)           # under a closure, saved or not
#   booked.hours(WeeklyHours.new(…))  # that fit the hours now but wouldn't fit these
#   booked.clock                      # what a time zone change moves (ClockTimes): open visits with a time
#   booked.clock_follow_ups           # and open request follow-ups with a time
#   booked.when_closed                # booked when the place is closed now, with why
class BookedVisits
  LIMIT = 500 # the most looked at; enough for a year of daily visits

  Entry = Data.define(:visit, :reason)

  def initialize(place)
    @place = place
    @business = place.is_a?(Business) ? place : place.business
  end

  def today = @place.today

  # Under the closure: at a time it covers (an "anytime" visit on a day it covers counts).
  def closure(closure)
    scheduled.select do |visit|
      next closure.covers?(visit.scheduled_on) if visit.anytime?

      # A visit running past midnight into a closed day counts too.
      days = [ visit.scheduled_on, visit.scheduled_on + 1 ].select { closure.covers?(_1) }
      days.any? { overlaps?(closure.period_on(_1), visit.starts_at...visit.ends_at) }
    end
  end

  # Fine with the hours now (or outside them only because of a closure) but on a closed day or
  # outside these hours.
  def hours(weekly)
    now = saved_hours
    proposed = OpeningHours.new(@place, weekly:)
    scheduled.select { |visit| hours_problems(proposed, visit).any? && hours_problems(now, visit).none? }
  end

  # Exactly what a time zone change moves (Business/Location#keep_booked_clock_times, ClockTimes):
  # open visits (scheduled or in progress, past dates included: owner, 2026-12-01) with a time, on
  # the place's clock (its jobs; for the business, those of locations on its time zone). Anytime
  # visits have no time to move. Build it from the place as saved, so times read in the old zone.
  def clock
    @clock ||= Tenancy.with_business(@business) do
      Visit.open.where.not(starts_at: nil).where(job_id: Job.where(location_id: location_ids(true)).select(:id))
           .includes(job: [ :location, { client: :contact_methods } ]).in_order.to_a
           .each { _1.association(:business).target = @business }
    end
  end

  # How many open request follow-ups with a time the change moves too.
  def clock_follow_ups
    Tenancy.with_business(@business) do
      RequestFollowUp.where(done_at: nil).where.not(starts_at: nil)
                     .where(service_request_id: ServiceRequest.where(location_id: location_ids(true)).select(:id)).count
    end
  end

  # Booked when the place is closed now (a closure, a closed day, outside the hours), with why.
  def when_closed
    hours = saved_hours
    scheduled.filter_map do |visit|
      problem = hours.problems(visit.scheduled_on, visit.anytime? ? nil : visit.starts_at, visit.anytime? ? nil : visit.needs_open_until).first
      Entry.new(visit, problem.message) if problem
    end
  end

  private

  # The saved weekly hours, even while the place holds a change not yet saved.
  def saved_hours = OpeningHours.new(@place, weekly: WeeklyHours.new(@place.weekly_hours_was))

  def scheduled
    @scheduled ||= Tenancy.with_business(@business) do
      Visit.scheduled.where(scheduled_on: today.., job_id: Job.where(location_id: location_ids(false)).select(:id))
           .includes(job: [ :location, { client: :contact_methods } ]).in_order.limit(LIMIT).to_a
           .each { _1.association(:business).target = @business }
    end
  end

  # The jobs' locations: this one; for the business, its main location (and jobs with none, from
  # before CAT-07), and on its clock, locations left on "same as the business" too.
  def location_ids(clock)
    return [ @place.id ] if @place.is_a?(Location) && !@place.primary?

    ids = Location.where(primary: true)
    ids = ids.or(Location.where(timezone: [ nil, "" ])) if clock
    [ nil, *ids.pluck(:id) ]
  end

  def hours_problems(hours, visit)
    from, to = visit.anytime? ? [ nil, nil ] : [ visit.starts_at, visit.needs_open_until ]
    hours.problems(visit.scheduled_on, from, to).reject { _1.kind == :closure }
  end

  def overlaps?(a, b) = a.begin < b.end && b.begin < a.end
end
