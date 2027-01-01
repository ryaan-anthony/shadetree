# Owner, 2026-12-01: after a time zone change (a business's, a location's, or a job moved to a
# location in another zone, CAT-07), booked visits and request follow-ups keep the clock times they
# were booked at, on their own date, in the new zone: 10 pm stays 10 pm.
#
# One UPDATE per table, so a business with thousands of open visits saves its settings quickly.
# Clock times read as Business#local_time does: one a spring-forward skips moves ahead, one a
# fall-back repeats is the first. A window whose end would no longer be after its start (02:00–03:00
# on a spring-forward night) keeps its length. lock_version moves, so a form opened before fails as
# stale rather than writing old times back. Nothing is recorded and nobody is told: a visit's
# client_told (JOB-05) is re-read the same way on its own date, so a change already waiting to be
# sent stays one and the times the client knows don't become a "change".
module ClockTimes
  module_function

  # Returns the number of records changed. `scope` is the open records on that clock.
  def keep(scope, from:, to:)
    from, to = [ from, to ].map { _1.tzinfo.identifier }
    return 0 if from == to

    sets = scope.klass.column_names.include?("client_told") ? VISIT_SETS : SETS
    scope.where.not(starts_at: nil).update_all([ sets, { from:, to: } ])
  end

  # The start and the window's end (NULL for none), re-read.
  def times(on, start, finish)
    new_start = reread(on, start)
    new_end = reread(on, finish)
    [ new_start, "(CASE WHEN #{finish} IS NULL THEN NULL WHEN #{new_end} <= #{new_start} THEN #{new_start} + (#{finish} - #{start}) ELSE #{new_end} END)" ]
  end

  # A stored UTC time's clock (to the minute) in `from`, put on `on` in `to`, as a UTC time.
  # Postgres takes the second of a repeated clock time; the first is earlier by the zone's own
  # fall-back shift (1 hour mostly, 30 minutes on Lord Howe Island): its offset 3 hours before,
  # less its offset then. Transitions are months apart, so 3 hours before is before this one.
  def reread(on, time)
    local = "(#{on} + date_trunc('minute', (#{time}) AT TIME ZONE 'UTC' AT TIME ZONE :from)::time)"
    later = "(#{local} AT TIME ZONE :to AT TIME ZONE 'UTC')"
    offset = ->(utc) { "((#{utc}) AT TIME ZONE 'UTC' AT TIME ZONE :to - (#{utc}))" }
    shift = "(#{offset.("#{later} - interval '3 hours'")} - #{offset.(later)})"
    earlier = "(#{later} - #{shift})"
    "(CASE WHEN #{shift} > interval '0' AND (#{earlier} AT TIME ZONE 'UTC' AT TIME ZONE :to) = #{local} THEN #{earlier} ELSE #{later} END)"
  end

  # What a client was told about a booked visit, re-read on its own "on" date: in
  # client_told (emails) or texted (NTF-09).
  def told(column)
    start, finish = "((#{column}->>'starts_at')::timestamptz AT TIME ZONE 'UTC')", "((#{column}->>'window_ends_at')::timestamptz AT TIME ZONE 'UTC')"
    new_start, new_end = times("(#{column}->>'on')::date", start, finish).map { "to_char(#{_1}, 'YYYY-MM-DD\"T\"HH24\\:MI\\:SS\"Z\"')" }
    "(CASE WHEN #{column}->>'state' = 'booked' AND #{column}->>'on' IS NOT NULL AND #{column}->>'starts_at' IS NOT NULL " \
      "THEN #{column} || jsonb_build_object('starts_at', #{new_start}, 'window_ends_at', #{new_end}) ELSE #{column} END)"
  end

  # The SET clauses, with :from and :to bound by #keep (to_char's colons escaped from binding).
  SETS = [ *times("scheduled_on", "starts_at", "window_ends_at").zip(%w[starts_at window_ends_at]).map { |sql, column| "#{column} = #{sql}" },
           "lock_version = lock_version + 1" ].join(", ").freeze
  VISIT_SETS = "#{SETS}, client_told = #{told("client_told")}, texted = #{told("texted")}".freeze
end
