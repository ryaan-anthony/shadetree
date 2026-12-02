# JOB-02: what's worth a second look before booking or moving visits: a time outside the
# location's hours (CAT-07), a day it's closed, a closure (CAT-06), or someone going who's already on
# another visit then. Warnings never stop the booking; staff can schedule anyway.
#
#   VisitWarnings.for([ visit ])   # => ["Marcus Reyes is on J-0003 Gutter cleaning then (9–11 am)."]
#
# A visit's time for these checks runs from its start to its end (a window's latest arrival plus
# the duration). "Anytime" visits are checked against the day only, and don't overlap anything.
#
# #502: a visit whose time has already passed, or whose date is more than 2 years away (a
# mistyped year), warns too.
#
# CLI-07: request follow-ups (RequestFollowUp) are checked the same way, against their request's
# location, and visits and follow-ups warn about each other.
class VisitWarnings
  # `name_requests: false` (JOB-07: someone who can't see requests) says a person "has a request
  # follow-up" rather than naming the client.
  def self.for(visits, hours: nil, name_requests: true) = new(visits, hours:, name_requests:).messages

  def initialize(visits, hours: nil, name_requests: true)
    @name_requests = name_requests
    @visits = Array(visits)
    @business = @visits.first&.business
    @hours = hours
  end

  def messages
    return [] if @visits.empty?

    several = @visits.size > 1
    @visits.flat_map do |visit|
      found = when_problems(visit) + hours_for(visit).problems(visit.scheduled_on, visit.starts_at, visit.ends_at).map(&:message) + overlaps(visit)
      several ? found.map { "#{visit.scheduled_on.strftime("%a, %b %-d")}: #{_1}" } : found
    end.uniq
  end

  FAR = 2.years # further ahead or back than this is likely a mistyped year (#502)
  GRACE = 15.minutes # a visit starting just now can be logged without a warning

  private

  # #502: visits only, when booked or when their time changes: crews log work after the fact, so
  # changing who went on a past visit doesn't warn again. A start time has passed 15 minutes
  # after it; a window, once its latest arrival has; "anytime", once the day has (on the visit's
  # own clock, CAT-07).
  def when_problems(visit)
    return [] unless visit.is_a?(Visit) && (visit.new_record? || time_changed?(visit))

    today = visit.time_zone.today
    if visit.scheduled_on > today + FAR then [ "That's more than 2 years away. Check the year." ]
    elsif visit.scheduled_on < today - FAR then [ "That's more than 2 years ago. Check the year." ]
    elsif visit.anytime? ? visit.scheduled_on < today : (visit.window_ends_at || (visit.starts_at + GRACE)) < Time.current
      [ visit.anytime? ? "That day has passed." : "That time has passed." ]
    else []
    end
  end

  # The day, arrival and clock times asked for against those saved, on the visit's own clock: a
  # changed zone (the business's, or the job's location's) re-reads the same clock times into
  # other moments, which isn't a change of time.
  def time_changed?(visit)
    clock = ->(time) { time&.in_time_zone(visit.time_zone)&.strftime("%H:%M") }
    asked = [ visit.scheduled_on, visit.timing, (visit.start_time.to_s.first(5).presence unless visit.anytime?), (visit.window_end_time.to_s.first(5).presence if visit.window?) ]
    asked != [ visit.scheduled_on_was, visit.timing_was, clock.(visit.starts_at_was), clock.(visit.window_ends_at_was) ]
  end

  # CAT-07: each visit is checked against its job's location's hours, closures and zone (a
  # follow-up against its request's).
  def hours_for(item)
    return @hours if @hours

    owner = item.is_a?(Visit) ? item.job : item.service_request
    (@by_location ||= {})[owner.location_id] ||= owner.location.then { OpeningHours.new(_1.nil? || _1.primary? ? item.business : _1) }
  end

  # Visits on the same date only: a visit running past midnight from the day before isn't seen.
  def overlaps(visit)
    return [] if visit.anytime? || visit.assignee_ids.empty?

    others.select { |other| other.scheduled_on == visit.scheduled_on && !(other.class == visit.class && other.id == visit.id) && !other.anytime? &&
                            other.starts_at < visit.ends_at && visit.starts_at < other.ends_at }
          .flat_map { |other| (other.assignee_ids & visit.assignee_ids).map { [ other, _1 ] } }
          .map { |other, user_id| "#{people[user_id]} #{busy_with(other)} then (#{other.time_label.delete_prefix("Arrive ")})." }
  end

  def busy_with(other)
    return "is on #{other.job.number} #{other.job.title}" if other.is_a?(Visit)

    @name_requests ? "has a #{other.summary}" : "has a request follow-up"
  end

  # Open visits and request follow-ups on the same days for anyone going, in one query each.
  def others
    @others ||= begin
      ids = @visits.flat_map(&:assignee_ids).uniq
      days = @visits.map(&:scheduled_on).uniq
      return @others = [] if ids.empty?

      found = Visit.open.where(scheduled_on: days).joins(:assignments).where(visit_assignments: { user_id: ids }).distinct.includes(job: :location, assignments: []).to_a +
              RequestFollowUp.where(scheduled_on: days, user_id: ids, done_at: nil).includes(service_request: %i[client location]).to_a
      found.each { _1.association(:business).target = @business } # one business (and its location count) for all of them, not one each
    end
  end

  def people = @people ||= User.where(id: @visits.flat_map(&:assignee_ids)).to_h { [ _1.id, _1.full_name ] }
end
