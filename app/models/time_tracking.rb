# JOB-11: time on client work, and what it bills.
#
# Each technician's stopped entries on a visit are added up per hourly line, then rounded once to
# the business's interval (3h41m at 15 minutes is 3.75 h). That rounded total is their done quantity
# on the line in JOB-09's work log: every change writes the difference as a new entry (source
# "time"), so the log stays append-only and billing reads one ledger.
#
# The estimate is what the job booked for the line plus the quote line's free quantity (a line with
# no quote line: what it booked). Past it, the business's setting decides:
# - "cap": done = min(tracked, estimate). The extra is QTE-10's overrun change order, the same path
#   as typed work beyond the quote (QuoteWork.confirm!, QuoteChangeOrder.draft_work_done!). A line
#   with no quote line (a recurring quote's occurrence, a job from scratch) has no change order to
#   go to: the extra isn't billed.
# - "bill_actual": the extra bills at the line's rate on an "Extra hours" line of the job's own
#   (no claim, so the quote line's claim check still holds), made at completion and recomputed on
#   every change until invoiced.
# A completed line keeps the setting it was completed under (job_line_items.over_estimate).
#
# Changes take JOB-09's lock order (the quote, the job, then the quote's lines); a change once a
# final bill (PAY-06) covers the line is refused until that invoice is voided. Completed jobs take
# changes until invoiced: the one exception to "done means done".
module TimeTracking
  class Refused < StandardError; end

  ROUNDING = [ 1, 5, 6, 10, 15, 30 ].freeze
  OVER_ESTIMATE = %w[cap bill_actual].freeze
  HOUR_UNITS = %w[hour hours hr hrs].freeze
  TIMER_LIMIT = 12.hours # a timer left running stops itself, marked "Check this time"
  OFFLINE_LIMIT = 24.hours # a start recorded offline keeps the phone's time up to this far back
  OFFLINE_AFTER = 2.minutes # a phone's time this much older than ours means it waited for signal

  module_function

  # --- Lines and hours -----------------------------------------------------------------------

  def hourly?(line) = HOUR_UNITS.include?(line.unit.to_s.strip.downcase) && line.extra_hours_for_id.nil?
  def hourly_lines(job) = job.line_items.reject(&:marked_for_destruction?).select { hourly?(_1) }

  # The line a new timer counts towards: the first hourly line with hours left, else the first.
  def default_line(job)
    lines = hourly_lines(job)
    logged = WorkEntry.where(job_line_item_id: lines.map(&:id)).group(:job_line_item_id).sum(:quantity)
    lines.find { logged.fetch(_1.id, 0).to_d < _1.quantity.to_d } || lines.first
  end

  # Seconds rounded once to the nearest interval, as hours (a half rounds up).
  def rounded_hours(seconds, minutes)
    intervals = (seconds.to_d / (minutes * 60)).round(0, BigDecimal::ROUND_HALF_UP)
    (intervals * minutes / 60).round(4)
  end

  # Hours and minutes as people say them: "3h 41m".
  def duration_label(seconds)
    minutes = (seconds.to_i / 60.0).floor
    hours, minutes = minutes.divmod(60)
    hours.zero? ? "#{minutes}m" : "#{hours}h #{minutes.to_s.rjust(2, "0")}m"
  end

  def hours_label(hours) = "#{QuoteWork.number(hours)} h"

  # A line's hours come from tracked time once anyone has tracked time on it.
  def time_driven?(line) = hourly?(line) && TimeEntry.stopped.exists?(job_line_item_id: line.id)

  # Of these lines, the ids of those with tracked time, in one query.
  def time_driven_ids(lines)
    hourly = Array(lines).select { hourly?(_1) }.map(&:id)
    hourly.empty? ? Set.new : TimeEntry.stopped.where(job_line_item_id: hourly).distinct.pluck(:job_line_item_id).to_set
  end

  # A line's tracked hours: its time entries' share of the log only. Hours typed in the work log
  # before the line had tracked time aren't counted once it has (JOB-09's log_work! refuses more).
  def tracked_hours(line) = WorkEntry.where(job_line_item_id: line.id, source: "time").sum(:quantity).to_d

  def mode(line) = line.over_estimate.presence || line.job.business.time_over_estimate

  # QTE-10's overrun change order skips hours billed on an Extra hours line instead.
  def bills_actual?(line) = time_driven?(line) && mode(line) == "bill_actual"

  # Rounded hours per [user id, visit id, line id], from stopped entries kept.
  def tracked(job, keys: nil)
    entries = TimeEntry.stopped.where(job_id: job.id).where.not(job_line_item_id: nil)
    seconds = entries.to_a.group_by { [ _1.user_id, _1.visit_id, _1.job_line_item_id ] }.transform_values { |list| list.sum(&:seconds) }
    seconds = seconds.slice(*keys) if keys
    seconds.transform_values { rounded_hours(_1, job.business.time_rounding_minutes) }
  end

  # --- Changes ---------------------------------------------------------------------------------

  # Every change: the quote's lock, then the job's, the job still open or completed (until
  # invoiced), then the block, which returns the entries it changed; then the log follows.
  # `strict`: a sent overrun change order with another figure refuses the change (typed entries and
  # edits); timers starting and stopping never wait on it, and the rest is offered once it's answered.
  def change!(job, by:, strict: true)
    Job.transaction do
      Quote.where(id: job.quote_id).lock.pluck(:id) if job.quote_id
      job.lock!
      raise Refused, "#{job.number} is cancelled, so its time can't change." if job.status == "cancelled"

      entries = Array(yield(job))
      apply!(job, entries, by:, strict:)
      entries.size == 1 ? entries.first : entries
    end
  end

  # The work log follows the entries changed (the caller holds the job's lock, and the quote's on
  # a completed job). Refused once a final bill covers a line they touch. Visit#finish! holds only
  # the job's lock (`quote_locked: false`), so the overrun change order follows once committed.
  def apply!(job, entries, by:, quote_locked: true, strict: true)
    keys = entries.flat_map { |entry| [ entry.job_line_item_id_before_last_save, entry.job_line_item_id ].uniq.map { [ entry.user_id, entry.visit_id, _1 ] } }
                  .reject { _1.last.nil? }.uniq
    lines = job.line_items.where(id: keys.map(&:last)).to_a
    refuse_billed!(lines)
    changed = write_log!(job, keys, by:)
    return if changed.empty?

    moved = lines.select { changed.include?(_1.id) }
    if job.status == "completed"
      reconfirm!(job, moved, by:, strict:)
    elsif quote_locked
      sync_open_overruns!(job, moved, by:, strict:)
    else
      ids = moved.map(&:id)
      ActiveRecord.after_all_transactions_commit do
        Tenancy.with_business(job.business) do
          Job.transaction do
            Quote.where(id: job.quote_id).lock.pluck(:id) if job.quote_id
            fresh = Job.lock.find(job.id)
            sync_open_overruns!(fresh, fresh.line_items.where(id: ids).to_a, by:, strict: false) if fresh.open?
          end
        end
      rescue StandardError => e
        Rails.error.report(e, context: { job_id: job.id })
      end
    end
  end

  # An open job's hourly lines past the estimate, with "cap": the overrun change order holds the
  # extra exactly, up or down (bill actual adds its Extra hours at completion instead).
  def sync_open_overruns!(job, lines, by:, strict:)
    return unless job.quote_id && !job.quote.recurring? && job.business.time_over_estimate == "cap"

    quote_lines = job.quote_lines
    lines.each do |line|
      next unless hourly?(line) && (claim = line.claim) && (quote_line = quote_lines[claim.quote_line_item_id])

      sync_overrun!(job, quote_line, [ tracked_hours(line) - estimate(line, quote_lines), 0 ].max, by:, strict:)
    end
  end

  # QTE-10's overrun change order for a time-driven line holds exactly `extra` hours past the quote:
  # a draft is set to it (raised or lowered, deleted when nothing's left); none waiting, one is
  # drafted (`create`). One already sent with another figure: `strict` refuses the time change until
  # it's withdrawn; otherwise (a visit or the job completing) it's left, and the rest is offered later.
  def sync_overrun!(job, quote_line, extra, by:, strict:, create: true)
    waiting = QuoteChangeOrder.where(quote_id: job.quote_id).waiting.includes(:line_items).first
    want = quote_line.quantity.to_d + extra
    if waiting.nil?
      QuoteChangeOrder.draft_work_done!(job, by:, extras: { quote_line.id => extra }) if create && extra.positive?
      return
    end
    ours = waiting.work_done? && waiting.job_id == job.id
    row = waiting.line_items.find { _1.quote_line_item_id == quote_line.id } if ours
    current = row ? row.quantity.to_d : quote_line.quantity.to_d
    return if !ours || current == want

    if waiting.draft?
      row.update!(quantity: want)
      waiting.reload
      waiting.changed? ? waiting.save! : waiting.destroy!
    elsif strict
      raise Refused, "#{waiting.label} offers #{QuoteWork.number(current - quote_line.quantity.to_d)} extra hours of #{quote_line.name} and is waiting " \
                     "for #{job.client.display_name}'s answer. Withdraw it first to change this time."
    end
  rescue QuoteChangeOrder::Refused
    nil # another change order waits: the extra is offered once it's answered
  end

  # Writes each group's difference; returns the line ids that moved.
  def write_log!(job, keys, by:)
    want = tracked(job, keys:)
    had = WorkEntry.where(job_id: job.id, source: "time").group(:user_id, :visit_id, :job_line_item_id).sum(:quantity).slice(*keys)
    lines = job.line_items.index_by(&:id)
    keys.filter_map do |user_id, visit_id, line_id|
      next unless (line = lines[line_id]) && hourly?(line)

      change = want.fetch([ user_id, visit_id, line_id ], 0).to_d - had.fetch([ user_id, visit_id, line_id ], 0).to_d
      next if change.zero?

      WorkEntry.create!(job:, job_line_item: line, visit_id:, user_id:, recorded_by: by, quantity: change, source: "time")
      line_id
    end.uniq
  end

  def refuse_billed!(lines)
    bills = bills_for(lines).map(&:invoice).uniq
    return if bills.empty?

    raise Refused, "This time is billed on #{bills.map(&:number).sort.to_sentence}. Void the invoice first to change it."
  end

  # The final bills covering these hourly lines: their own, their Extra hours lines', and overrun
  # work billed apart on the job's own invoice for their quote line (QTE-10's "Extra work").
  def bills_for(lines)
    lines = Array(lines).compact
    return InvoiceLineItem.none if lines.empty?

    ids = lines.map(&:id) + JobLineItem.where(extra_hours_for_id: lines.map(&:id)).ids
    quote_line_ids = JobClaim.where(job_line_item_id: lines.map(&:id)).pluck(:quote_line_item_id)
    apart = InvoiceLineItem.final_bills.joins(:invoice).where(invoices: { job_id: lines.map(&:job_id).uniq }, job_line_item_id: nil, quote_line_item_id: quote_line_ids)
    InvoiceLineItem.final_bills.where(job_line_item_id: ids).or(InvoiceLineItem.final_bills.where(id: apart.select(:id))).includes(:invoice)
  end

  # The job's hourly lines whose entries can't change any more (the pages hide Edit): one look.
  def locked_line_ids(job)
    lines = hourly_lines(job)
    bills = bills_for(lines).to_a
    return Set.new if bills.empty?

    extra_of = JobLineItem.where(extra_hours_for_id: lines.map(&:id)).pluck(:id, :extra_hours_for_id).to_h
    claims = JobClaim.where(job_line_item_id: lines.map(&:id)).pluck(:quote_line_item_id, :job_line_item_id).to_h
    bills.filter_map { extra_of[_1.job_line_item_id] || (_1.job_line_item_id || claims[_1.quote_line_item_id]) }.to_set
  end

  # --- Timers ----------------------------------------------------------------------------------

  # Starts the user's timer on a visit they're going on. Their timer running elsewhere stops first
  # (one at a time). `at` and `sent`: the phone's clock when Start was tapped and when it was sent;
  # a start that waited for signal keeps how long ago it was tapped (up to 24 hours), whatever the
  # phone's clock says the time is.
  def start!(visit, user:, line: nil, at: nil, sent: nil)
    raise Refused, "This visit is #{visit.status_label.downcase}." unless visit.open?

    TimeEntry.running.where(user_id: user.id).where.not(visit_id: visit.id).find_each { stop!(_1, by: user) }
    started, offline = start_time(at, sent)
    change!(visit.job, by: user, strict: false) do |job|
      raise Refused, "#{job.number} is #{job.status_label.downcase}." unless job.open?
      raise Refused, "Your timer is already running." if TimeEntry.running.exists?(user_id: user.id)

      line ||= default_line(job)
      entry = TimeEntry.create!(job:, visit:, user:, job_line_item: line, started_at: started, offline:, source: "timer", created_by: user)
      entry.changes_made.create!(user:, action: "started")
      entry
    end
  rescue ActiveRecord::RecordNotUnique
    raise Refused, "Your timer is already running."
  end

  def start_time(at, sent)
    tapped, posted = [ at, sent ].map { phone_time(_1) }
    waited = tapped && posted ? posted - tapped : 0
    return [ Time.current, false ] unless waited > OFFLINE_AFTER

    [ Time.current - [ waited, OFFLINE_LIMIT ].min, true ]
  end

  def phone_time(value)
    Time.iso8601(value.to_s)
  rescue ArgumentError
    nil
  end

  # Stops a running timer. `limit`: the 12-hour stop, marked "Check this time".
  def stop!(entry, by:, limit: false)
    change!(entry.job, by:, strict: false) do
      entry.reload
      raise Refused, "That timer was already stopped." unless entry.running?

      stop_now!(entry, by:, limit:)
    end
  end

  # The caller holds the job's lock: Visit#finish! and Job#complete! stop the visit's timers.
  def stop_now!(entry, by:, limit: false)
    stopped = [ Time.current, entry.started_at + TIMER_LIMIT ].min
    entry.update!(stopped_at: stopped, check_time: limit || stopped < Time.current)
    entry.changes_made.create!(user: (by unless limit), action: "stopped")
    entry
  end

  # A visit completed or cancelled, or its job completed: everyone's timers on it stop. The job is
  # open (the caller holds its lock), so only the log moves.
  def stop_visits!(job, visits, by:)
    running = TimeEntry.running.where(visit_id: Array(visits).map(&:id)).to_a
    return if running.empty?

    running.each { stop_now!(_1, by:) }
    apply!(job, running, by:, quote_locked: false)
  end

  # --- Typed entries and edits -----------------------------------------------------------------

  # A typed entry. `by` may be the user (their own) or the office (anyone's).
  def add!(visit, user:, by:, started_at:, stopped_at:, line: nil)
    change!(visit.job, by:) do |job|
      entry = TimeEntry.create!(job:, visit:, user:, job_line_item: line || default_line(job), started_at:, stopped_at:, source: "typed", created_by: by)
      entry.changes_made.create!(user: by, action: "added")
      entry
    end
  end

  # A change to an entry's times or line; a running timer's start can be corrected too.
  def edit!(entry, by:, started_at:, stopped_at:, line:)
    change!(entry.job, by:) do
      entry.reload
      raise Refused, "That time was removed." if entry.removed?

      before = entry.slice(:started_at, :stopped_at, :job_line_item_id)
      entry.assign_attributes(started_at:, stopped_at: (entry.running? && stopped_at.nil? ? nil : stopped_at), job_line_item: line)
      next [] unless entry.changed?

      entry.check_time = false
      entry.save!
      entry.changes_made.create!(user: by, action: "edited", previous_started_at: before["started_at"], previous_stopped_at: before["stopped_at"],
                                 previous_job_line_item_id: before["job_line_item_id"])
      entry
    end
  end

  def remove!(entry, by:)
    change!(entry.job, by:) do
      entry.reload
      next [] if entry.removed?

      entry.update!(removed_at: Time.current)
      entry.changes_made.create!(user: by, action: "removed", previous_started_at: entry.started_at, previous_stopped_at: entry.stopped_at,
                                 previous_job_line_item_id: entry.job_line_item_id)
      entry
    end
  end

  # The user's other entries this one overlaps (allowed, with a warning).
  def overlaps(entry)
    return [] unless entry.persisted? && entry.stopped_at

    TimeEntry.kept.where(user_id: entry.user_id).where.not(id: entry.id)
             .where("started_at < ? AND COALESCE(stopped_at, ?) > ?", entry.stopped_at, Time.current, entry.started_at).to_a
  end

  # --- Completion ------------------------------------------------------------------------------

  # #643: where the Complete dialog's hours box starts for an hourly line: the tracked hours, else
  # what the crew logged, else what the job booked (JOB-09: "else what was booked"). `logged`:
  # Job#done_so_far's figure for it.
  def completion_hours(line, logged)
    return tracked_hours(line) if time_driven?(line)

    logged.to_d.positive? ? logged.to_d : line.quantity.to_d
  end

  # #643: the Complete dialog's hours ({ job line id => hours }). A line left where it started
  # confirms that; a different figure is written as office time (TimeTracking.add!, with its
  # history) for the difference, so tracked time is what bills, never a typed quantity. Less than
  # what's tracked is refused: change the entries. With no visit to put time on, the figure is
  # confirmed as typed. Returns { line id => hours } to confirm as typed. The caller holds the
  # quote's and the job's locks; the job is open and its timers stopped.
  def hours_at_completion!(job, hours, by:)
    return {} if hours.empty?

    logged = job.done_so_far
    minutes = job.business.time_rounding_minutes
    hourly_lines(job).each_with_object({}) do |line, typed|
      next unless (want = hours[line.id])

      want = want.to_d
      start = completion_hours(line, logged[line.id])
      next typed[line.id] = want if want == start && !time_driven?(line)
      next if want == start

      tracked = time_driven?(line) ? tracked_hours(line) : 0
      raise Refused, "#{line.name} has #{hours_label(tracked)} tracked. To bill less, change its time under Time." if want < tracked

      extra = want - tracked
      visit = completion_visit(job)
      next typed[line.id] = want if extra.zero? || visit.nil? || by.nil?
      raise Refused, "Type #{line.name}'s hours in steps of #{minutes} minutes (your time rounding), like #{hours_label(rounded_hours(extra * 3600, minutes) + tracked)}." if rounded_hours(extra * 3600, minutes) != extra

      add_office_time!(job, visit, line, extra, by:)
    end
  end

  # The visit office time goes on: the latest done or under way, else the latest dated by today,
  # else the first.
  def completion_visit(job)
    visits = job.visits.where.not(status: "cancelled").order(:scheduled_on, :id).to_a
    visits.reverse.find { _1.status.in?(%w[completed in_progress]) } || visits.reverse.find { _1.scheduled_on <= job.business.today } || visits.first
  end

  # `hours` of office time on `line`, ending now, in entries of at most 24 hours.
  def add_office_time!(job, visit, line, hours, by:)
    left = (hours * 3600).to_i
    stop = Time.current
    while left.positive?
      length = [ left, TimeEntry::MAX_LENGTH.to_i ].min
      entry = TimeEntry.create!(job:, visit:, user: by, job_line_item: line, started_at: stop - length, stopped_at: stop, source: "typed", created_by: by)
      entry.changes_made.create!(user: by, action: "added")
      apply!(job, [ entry ], by:, strict: false)
      stop -= length
      left -= length
    end
  end

  # Job#complete!: what each time-driven hourly line confirms (tracked time wins over a typed
  # number), and the hours past the estimate that bill on an Extra hours line.
  def for_completion(job, done)
    extras = {}
    lines = job.quote_lines
    hourly_lines(job).select { time_driven?(_1) }.each do |line|
      tracked = tracked_hours(line)
      estimate = estimate(line, lines)
      done[line.id] = tracked
      next unless tracked > estimate

      case job.business.time_over_estimate
      when "bill_actual" then done[line.id], extras[line.id] = estimate, tracked - estimate
      else done[line.id] = estimate unless line.claim # no change order to go to
      end
    end
    [ done, extras ]
  end

  # After QuoteWork.confirm!: each time-driven line keeps the setting it was completed under, the
  # extra hours get their line, and a waiting overrun draft is set to exactly what's over (`overrun`,
  # { quote line id => hours }: Job#complete! drafts one if none waits).
  def completed!(job, extras, overrun = {})
    quote_lines = job.quote_lines
    hourly_lines(job).select { time_driven?(_1) }.each do |line|
      line.update_columns(over_estimate: job.business.time_over_estimate)
      set_extra_hours!(job, line, extras.fetch(line.id, 0))
      next unless job.business.time_over_estimate == "cap" && (claim = line.claim) && (quote_line = quote_lines[claim.quote_line_item_id])

      sync_overrun!(job, quote_line, overrun.fetch(quote_line.id, 0).to_d, by: nil, strict: false, create: false)
    end
    job.line_items.reset
  end

  # Reopening: what completion added goes (no invoice that isn't void bills the job).
  def reopened!(job)
    JobLineItem.where(job_id: job.id).where.not(extra_hours_for_id: nil).find_each(&:delete)
    JobLineItem.where(job_id: job.id).where.not(over_estimate: nil).update_all(over_estimate: nil)
    job.line_items.reset
  end

  # A completed job's hourly line after a time change: its quantity, its claim (never below what
  # it booked), and the extra past the estimate (an overrun change order, or Extra hours).
  def reconfirm!(job, lines, by:, strict: true)
    quote_lines = job.quote_lines
    overruns = {}
    lines.each do |line|
      line.reload
      next unless line.booked_quantity && hourly?(line)

      tracked = tracked_hours(line)
      estimate = estimate(line, quote_lines)
      quantity = [ tracked, estimate ].min
      extra = tracked - quantity
      if (claim = line.claim) && (quote_line = quote_lines[claim.quote_line_item_id])
        booked = claim.quantity.to_d - claim.extra_quantity.to_d
        target = [ booked, quantity ].max
        QuoteWork.bump!(quote_line, target - claim.quantity.to_d)
        claim.update!(quantity: target, extra_quantity: target - booked, overrun_quantity: (mode(line) == "cap" ? extra : 0))
        overruns[quote_line] = extra if mode(line) == "cap"
      end
      line.update_columns(quantity:, updated_at: Time.current)
      set_extra_hours!(job, line, mode(line) == "bill_actual" ? extra : 0)
    end
    job.line_items.reset
    job.save! # the cached totals (and a quote's other jobs', #507)
    if job.quote_id
      QuoteWork.refresh!(job.quote_id, by:)
      overruns.each { |quote_line, extra| sync_overrun!(job, quote_line, extra, by:, strict:) }
    end
  end

  # Booked plus the quote line's free quantity; a line with no quote line, what it booked.
  def estimate(line, quote_lines)
    booked = line.booked_quantity || line.quantity
    claim = line.claim
    quote_line = claim && quote_lines[claim.quote_line_item_id]
    quote_line ? claim.quantity.to_d + quote_line.to_do_quantity : booked.to_d
  end

  # The job's own "Extra hours" line for an hourly line: made, changed or removed.
  def set_extra_hours!(job, line, quantity)
    extra = JobLineItem.find_by(extra_hours_for_id: line.id)
    if quantity.positive?
      attributes = { quantity:, booked_quantity: quantity, unit_price_cents: line.unit_price_cents, taxable: line.taxable, unit: line.unit }
      if extra
        extra.update_columns(attributes.merge(updated_at: Time.current))
      else
        JobLineItem.create!(attributes.merge(job:, extra_hours_for_id: line.id, name: "#{line.name}: extra hours", position: line.position,
                                             description: "Hours past the estimate, at the same rate.", catalog_item_id: line.catalog_item_id,
                                             discount_kind: ("percent" if line.discount_kind == "percent"), discount_percent: (line.discount_percent if line.discount_kind == "percent")))
      end
    elsif extra
      extra.delete
    end
  end
end
