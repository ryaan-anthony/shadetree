# JOB-11: time entries as people read them, in the visit's location zone. Hours only, never money
# (technicians see these too, JOB-04).
module TimeEntriesHelper
  def clock(time, zone) = time.in_time_zone(zone).strftime("%-l:%M %P")

  # "Tue, Dec 2 · 9:00 am – 12:41 pm" (the stop's day added when it's another day), or "since 9:00 am".
  def time_entry_span(entry)
    zone = entry.time_zone
    start = entry.started_at.in_time_zone(zone)
    day = start.strftime("%a, %b %-d")
    return "#{day} · since #{clock(start, zone)}" if entry.stopped_at.nil?

    stop = entry.stopped_at.in_time_zone(zone)
    "#{day} · #{clock(start, zone)} – #{clock(stop, zone)}#{stop.to_date == start.to_date ? "" : " (#{stop.strftime("%b %-d")})"}"
  end

  # The marks an entry carries.
  def time_entry_badges(entry)
    safe_join([ (status_badge(:time_entry, "running") if entry.running?), (status_badge(:time_entry, "check_time") if entry.check_time),
                (badge("Recorded offline", tone: :neutral, dot: false) if entry.offline), (badge("Typed", tone: :neutral, dot: false) if entry.source == "typed") ].compact, " ")
  end

  # "Changed by Sam Rivera, Dec 2 at 3:00 pm: was 9:00 am – 11:00 am".
  def time_entry_change_line(change, entry)
    zone = entry.time_zone
    who = change.user&.full_name || "Stopped by itself"
    text = "#{change.label}#{" by #{who}" if change.user}#{" (#{who.downcase})" unless change.user}, #{change.created_at.in_time_zone(zone).strftime("%b %-d at %-l:%M %P")}"
    return text unless change.previous?

    was = change.previous_stopped_at ? "#{clock(change.previous_started_at, zone)} – #{clock(change.previous_stopped_at, zone)}" : "since #{clock(change.previous_started_at, zone)}"
    line = change.previous_job_line_item_id && change.previous_job_line_item_id != entry.job_line_item_id ? JobLineItem.find_by(id: change.previous_job_line_item_id)&.name : nil
    "#{text}: was #{was}#{" on #{line}" if line}"
  end

  # One person's stopped entries on a visit, rounded per hourly item as billing rounds them:
  # "3h 41m → 3.75 h", or with several items "Pruning 1h 41m → 1.75 h, Mulching 16m → 0.25 h". Nil
  # with nothing stopped.
  def tracked_by_item(entries, business = current_business)
    groups = entries.reject { _1.stopped_at.nil? || _1.removed? }.group_by(&:job_line_item)
    return if groups.empty?
    return tracked_label(groups.values.first.sum(&:seconds), business) if groups.one?

    groups.sort_by { |line, _| [ line ? 0 : 1, line&.position.to_i ] }.map { |line, list| "#{line&.name || "No hourly item"} #{tracked_label(list.sum(&:seconds), business)}" }.join(", ")
  end

  # Per person on a visit: "3h 41m → 3.75 h".
  def tracked_label(seconds, business = current_business)
    "#{TimeTracking.duration_label(seconds)} → #{TimeTracking.hours_label(TimeTracking.rounded_hours(seconds, business.time_rounding_minutes))}"
  end
end
