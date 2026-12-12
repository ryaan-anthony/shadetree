# JOB-10: a quote that repeats (weekly mowing, monthly pest control). Set up in the quote builder:
# how often, the first date and an end (after N visits, on a date, or until stopped), with the crew
# and arrival time each visit takes. The client approves once; the series then makes a job per
# occurrence, each with the quote's lines at full quantities (fixed discounts included, nothing
# claimed: JOB-09) and one visit on its date, billed on its own when it's completed (PAY-06).
#
# Jobs are made for the next occurrence plus everything within HORIZON_DAYS of the business's
# today: when the series starts (on approval), then nightly (SeriesJobsJob). Making is idempotent:
# each run takes the quote's lock and then the series' row and makes only occurrence numbers no job
# has, and jobs (series_id, occurrence) is unique. A missed run catches up, but an occurrence whose
# date has passed is never made: it's recorded as missed for the office.
#
# Lock order (JOB-09's, with the series after the quote): the quote, the series, then jobs by id.
#
# The client hears once, with a "Your schedule" email listing the coming dates; the visits the
# series makes send no "visit booked" email and fire no NTF-04 visit_scheduled automation (what was
# held back is in the quote's history). Later changes and the day-before reminders go as usual.
class JobSeries < ApplicationRecord
  self.table_name = "job_series"
  include BusinessOwned

  FREQUENCIES = { "weekly" => "Weekly", "every_2_weeks" => "Every 2 weeks", "monthly" => "Monthly", "months" => "Every few months" }.freeze
  ENDS = { "count" => "After a number of visits", "date" => "On a date", "never" => "When you stop it" }.freeze
  HORIZON_DAYS = 60
  MAX_COUNT = 520 # ten years of weekly visits
  MONTHS = (2..12)

  class Refused < StandardError; end

  belongs_to_business_record :quote, inverse_of: :series
  belongs_to :stopped_by, class_name: "User", optional: true
  has_many :jobs, -> { order(:occurrence) }, foreign_key: :series_id, inverse_of: :series, dependent: :restrict_with_exception

  validates :frequency, inclusion: { in: FREQUENCIES.keys }
  validates :ends, inclusion: { in: ENDS.keys }
  validates :timing, inclusion: { in: ArrivalTiming::TIMINGS }
  validates :interval_months, numericality: { only_integer: true, in: MONTHS, message: "must be from 2 to 12" }
  validates :occurrences_count, numericality: { only_integer: true, in: 2..MAX_COUNT, message: "must be from 2 to #{MAX_COUNT}" }, allow_nil: true
  validates :duration_minutes, numericality: { only_integer: true, in: 5..ArrivalTiming::MAX_DURATION, message: "must be between 5 minutes and 24 hours" }
  validate :clock_times_read
  validate :crew_on_the_team
  validate { errors.add(:ends_on, "must be on or after the first visit") if ends_on && starts_on && ends_on < starts_on }

  # --- The builder ---------------------------------------------------------------------

  # The builder's fields (quote[series][...]): what's typed is kept, even half done, so autosave
  # never loses it; #problem says what's missing before the quote can go out.
  def assign_builder(params)
    params = params.to_h.stringify_keys
    self.frequency = params["frequency"].presence_in(FREQUENCIES.keys) || frequency if params.key?("frequency")
    self.interval_months = params["interval_months"].to_s.strip.to_i.clamp(MONTHS.min, MONTHS.max) if params["interval_months"].present?
    self.starts_on = Visit.parse_date(params["starts_on"]) if params.key?("starts_on")
    self.ends = params["ends"].presence_in(ENDS.keys) || ends if params.key?("ends")
    self.occurrences_count = params["occurrences_count"].to_s.strip.then { _1.match?(/\A\d{1,4}\z/) ? _1.to_i : nil } if params.key?("occurrences_count")
    self.ends_on = Visit.parse_date(params["ends_on"]) if params.key?("ends_on")
    self.timing = params["timing"].presence_in(ArrivalTiming::TIMINGS) || timing if params.key?("timing")
    self.start_time = params["start_time"].to_s.strip.first(5).presence if params.key?("start_time")
    self.window_end_time = params["window_end_time"].to_s.strip.first(5).presence if params.key?("window_end_time")
    if params["duration_hours"].present?
      hours = BigDecimal(params["duration_hours"].to_s.strip, exception: false)
      self.duration_minutes = (hours * 60).round if hours
    end
    self.crew_ids = Array(params["crew_ids"]).compact_blank.map(&:to_i).uniq if params.key?("crew_ids")
  end

  def duration_hours = (duration_minutes.to_d / 60).round(2).to_s("F").sub(/\.0\z/, "")

  # Today where the work happens (CAT-07: the quote's location, else the business).
  def today = (quote&.location || business).today

  # What stops the quote going out, in words; nil when it can.
  def problem(today: self.today)
    if starts_on.nil? then "Choose the date of the first visit."
    elsif starts_on < today then "The first visit's date has passed. Choose a new one."
    elsif ends == "count" && occurrences_count.nil? then "Say how many visits there are."
    elsif ends == "date" && ends_on.nil? then "Choose the date the visits end."
    elsif timing != "anytime" && start_time.blank? then "Choose the visits' arrival time."
    elsif timing == "window" && window_end_time.blank? then "Choose the latest arrival time."
    elsif timing == "window" && window_end_time <= start_time then "The latest arrival must be after the window starts."
    elsif !valid? then errors.full_messages.to_sentence
    end
  end

  # #649: a new series starts with the only member who works visits on its crew, as a single
  # visit's form does (#289), so a one-person business's visits show on their day. Every place
  # that sets up a series starts from this (the quote's Repeat card; #650 a job's).
  def self.default_crew_ids(business) = Array(business.sole_member_who_can(:field_work)&.user_id)

  def use_default_crew
    self.crew_ids = self.class.default_crew_ids(business || quote.business) if crew_ids.empty?
    self
  end

  # Visits made with no one on them show on no one's day (#649): the office is warned.
  NO_CREW = "No one is assigned to these visits"
  def unassigned? = crew_ids.empty?

  # A new series for `quote` with this one's settings (Duplicate).
  def copy_for(quote)
    quote.build_series(attributes.slice(*%w[frequency interval_months starts_on ends occurrences_count ends_on timing start_time window_end_time duration_minutes crew_ids]))
  end

  # --- Dates -----------------------------------------------------------------------------

  # Occurrence n's date (from 1). A month's day past its end is the month's last day, worked out
  # from the first date each time (Jan 31, Feb 28, Mar 31).
  def date_of(number)
    return unless starts_on && number.to_i >= 1

    step = number.to_i - 1
    case frequency
    when "weekly" then starts_on + (7 * step)
    when "every_2_weeks" then starts_on + (14 * step)
    when "monthly" then starts_on >> step
    else starts_on >> (interval_months * step)
    end
  end

  # How many the quote was approved for: nil with no end. Worked out once while the rule is the same.
  def planned_count
    counts[:planned] = case ends
    when "count" then occurrences_count
    when "date" then count_through(ends_on) if ends_on
    end unless counts.key?(:planned)
    counts[:planned]
  end

  # How many occurrences fall on or before `date`.
  def count_through(date)
    return 0 unless starts_on && date && date >= starts_on

    (1..MAX_COUNT).find { date_of(_1 + 1) > date } || MAX_COUNT
  end

  # The last occurrence that will happen (the end, or the stop): nil while it goes on.
  def last_number
    counts[:last] = [ planned_count, (count_through(stopped_after) if stopped_at) ].compact.min unless counts.key?(:last)
    counts[:last]
  end

  # With an end (or a stop): the occurrences still to be paid for: up to the last, not skipped,
  # missed or cancelled, and not billed on an invoice that went out. nil with no end. PAY-07 (#574)
  # credits deposits against these.
  def occurrences_left
    last = last_number or return nil
    made = jobs.to_a.index_by(&:occurrence)
    billed = InvoiceJob.where(job_id: made.values.map(&:id), invoice_id: Invoice.where.not(status: "void").where.not(sent_at: nil).select(:id)).pluck(:job_id).to_set
    (1..last).count do |number|
      job = made[number]
      !skipped.include?(number) && !missed.include?(number) && !(job && (job.status == "cancelled" || billed.include?(job.id)))
    end
  end

  def planned?(number) = number.to_i.between?(1, last_number || MAX_COUNT)

  def stopped? = stopped_at.present?
  def started? = started_at.present?

  # Jobs are made while the quote is approved, the series isn't stopped and the client is active
  # (archiving the client pauses it; erasing them stops it).
  def makes_jobs? = quote.approved? && !stopped? && !quote.client.archived? && !quote.client.erased?

  # Every occurrence that will happen has a job, or was skipped or missed.
  def made_all?
    last = last_number or return false
    taken = taken_numbers
    (1..last).all? { taken.include?(_1) }
  end

  # The series has ended: nothing more to make, and none of its jobs is open. The quote closes.
  def ended? = made_all? && jobs.none?(&:open?)

  def taken_numbers = jobs.map(&:occurrence).to_set | skipped | missed

  # "3 of 12 done" (the last after a stop), or "3 done" with no end.
  def done_label = last_number ? "#{done_count} of #{last_number} done" : "#{done_count} done"

  def reload(...)
    @counts = nil
    super
  end

  # The client archived: no jobs are made meanwhile (staff are told which dates are left).
  def paused? = quote.approved? && !stopped? && quote.client.archived?

  # --- In words ------------------------------------------------------------------------------

  # "Monthly", "Every 3 months".
  def frequency_label = frequency == "months" ? "Every #{interval_months} months" : FREQUENCIES.fetch(frequency)

  # "Monthly from Jan 5, 12 times; $85.00 each" (the client page, the PDF and the builder).
  def summary(each = quote.totals.total)
    from = (" from #{date_label(starts_on)}" if starts_on)
    until_text = case ends
    when "count" then (", #{occurrences_count} times" if occurrences_count)
    when "date" then (" to #{date_label(ends_on)}" if ends_on)
    else ", until stopped"
    end
    "#{frequency_label}#{from}#{until_text}; #{each.format} each"
  end

  # "Mow the lawn (3 of 12)", or "(3)" with no end.
  def job_title(number, base)
    suffix = " (#{number}#{" of #{planned_count}" if planned_count})"
    base.truncate(120 - suffix.length, separator: " ") + suffix
  end

  def date_label(date) = date.strftime(date.year == business.today.year ? "%b %-d" : "%b %-d, %Y")

  # The arrival time as each visit has it: "Arrive 8–10 am", "9 am", "Anytime".
  def time_label
    sample = Visit.new(business:, scheduled_on: starts_on || business.today, timing:, start_time:, window_end_time:, duration_minutes:)
    sample.send(:place_times)
    timing == "anytime" || sample.starts_at.nil? || (timing == "window" && sample.window_ends_at.nil?) ? "Anytime" : sample.time_label
  end

  # Active members of the crew, as the visits take them.
  def crew = business.business_users.active.includes(:user).where(user_id: crew_ids).map(&:user).sort_by(&:full_name)

  # --- The occurrences, for the quote page and the client page ----------------------------------

  # number, date (the job's visit date once made), state (:done, :upcoming, :cancelled, :skipped,
  # :missed, :planned for one not made yet), job.
  Occurrence = Data.define(:number, :on, :state, :job)

  def occurrences(upcoming: 4)
    made = jobs.includes(:visits).index_by(&:occurrence)
    last = [ made.keys.max, skipped.max, missed.max ].compact.max.to_i
    list = (1..last).map { occurrence(_1, made[_1]) }
    number = last
    while list.count { _1.state == :planned } < upcoming && planned?(number + 1)
      number += 1
      list << occurrence(number, nil)
    end
    list
  end

  def occurrence(number, job)
    state = if skipped.include?(number) then :skipped
    elsif missed.include?(number) then :missed
    elsif job.nil? then :planned
    elsif job.status == "completed" then :done
    elsif job.status == "cancelled" then :cancelled
    elsif job.visits.any?(&:open?) then :upcoming
    elsif job.visits.any? { _1.status == "completed" } then :visited
    else :planned
    end
    Occurrence.new(number:, on: (job && visit_date(job)) || date_of(number), state:, job:)
  end

  # The next booked visit's date, from today: nil when none is booked.
  def next_booked_on(today: self.today) = Visit.open.where(job_id: jobs.select(&:open?).map(&:id)).where(scheduled_on: today..).minimum(:scheduled_on)

  # The next date something happens: an open job's next visit, else the next one to be made.
  def next_date(today: self.today)
    booked = next_booked_on(today:)
    return booked if booked || stopped?

    taken = taken_numbers
    (1..(last_number || MAX_COUNT)).each do |number|
      date = date_of(number)
      return date if date >= today && !taken.include?(number)
      return if date > today + (3 * 366)
    end
    nil
  end

  def done_count = jobs.count { _1.status == "completed" }

  # --- Making jobs ---------------------------------------------------------------------------

  # The first run, on approval: makes what's due, then sends the client's "Your schedule" email.
  # Later runs (and a retry, if the first failed) are #make_due!.
  def start!(by: nil) = make_due!(by:)

  # Makes the jobs that are due (see the class comment). Returns them. Safe to run any number of
  # times: under the locks, only occurrence numbers no job has are made.
  def make_due!(by: nil, today: nil)
    made = []
    transaction do
      Quote.where(id: quote_id).lock.pluck(:id)
      lock!
      quote.reload
      next unless makes_jobs?

      today ||= self.today
      made, newly_missed = make_occurrences(today, by:)
      update_columns(missed: (missed + newly_missed).sort) if newly_missed.any?
      QuoteEvent.record!(quote, :series_missed, by: nil, occurrences: newly_missed.map { [ _1, date_of(_1).iso8601 ] }) if newly_missed.any?
      record_made(made, by:) if made.any?
      first = !started?
      if first
        update_columns(started_at: Time.current)
        QuoteEvent.record!(quote, :series_started, by:, summary: summary)
        send_schedule(made, by:)
      end
      clear_failure!
      keep_links_alive!(today)
      quote.refresh_progress!(by:)
    end
    made
  end

  # Skips occurrence `number`: one with a job cancels it (JOB-01, the client told as usual); one
  # not made yet never will be. A job that's done can't be skipped.
  def skip!(number, by:)
    number = number.to_i
    transaction do
      Quote.where(id: quote_id).lock.pluck(:id)
      lock!
      raise Refused, "That visit isn't part of this series." unless planned?(number)
      raise Refused, "That visit is already skipped." if skipped.include?(number)

      job = jobs.find_by(occurrence: number)
      raise Refused, "#{job.number} is done, so it can't be skipped." if job&.status == "completed"
      raise Refused, "#{job.number} is under way. Open the job to finish or cancel it." if job&.status == "in_progress"

      job.cancel!(by:, reason: "Visit skipped") if job&.open?
      update_columns(skipped: (skipped + [ number ]).sort, updated_at: Time.current)
      QuoteEvent.record!(quote, :occurrence_skipped, by:, occurrence: number, on: (job && visit_date(job) || date_of(number)).iso8601, job: job&.number)
      quote.reload.refresh_progress!(by:)
    end
    jobs.reset
    self
  end

  # Stops the series after `after` (the last date that still happens; a new quote replacing it
  # stops it at the switch date): no more jobs are made, and those made for later dates that
  # haven't started are cancelled (the client told as usual).
  def stop!(after:, by:)
    date = Visit.parse_date(after) or raise Refused, "Choose the last date that still happens."
    transaction do
      Quote.where(id: quote_id).lock.pluck(:id)
      lock!
      raise Refused, "This series is already stopped." if stopped?
      raise Refused, "Choose today or a later date." if date < today
      if (done = last_done_date) && date < done
        raise Refused, "A visit on #{date_label(done)} is already done. Choose that day or later."
      end

      update_columns(stopped_at: Time.current, stopped_after: date, stopped_by_id: by&.id, updated_at: Time.current)
      later = jobs.reload.select { _1.status.in?(%w[unscheduled scheduled]) && visit_date(_1) > date }
      later.each { _1.cancel!(by:, reason: "Series stopped") }
      QuoteEvent.record!(quote, :series_stopped, by:, after: date.iso8601, cancelled: later.map(&:number))
      quote.reload.refresh_progress!(by:)
    end
    jobs.reset
    self
  end

  # The latest date a visit of this series was done: Stop can't end it before then.
  def last_done_date
    Visit.where(job_id: jobs.map(&:id), status: "completed").maximum(:scheduled_on)
  end

  # The earliest date Stop accepts.
  def earliest_stop_date = [ today, last_done_date ].compact.max

  # A job of this series that mustn't reopen: its occurrence was skipped, or comes after the end or
  # the stop. Nil when it may.
  def reopen_refusal(job)
    if skipped.include?(job.occurrence) then "Visit #{job.occurrence} was skipped, so #{job.number} can't be reopened."
    elsif !planned?(job.occurrence) then "These visits stopped before visit #{job.occurrence}, so #{job.number} can't be reopened."
    end
  end

  # INS-02: erasing the client stops the series (nothing more is made or sent).
  def self.stop_for_erasure!(quotes)
    where(quote_id: quotes.map(&:id), stopped_at: nil).find_each do |series|
      series.update_columns(stopped_at: Time.current, stopped_after: series.today, stop_reason: "client_erased", updated_at: Time.current)
    end
  end

  # The nightly run (SeriesJobsJob) for one business: every series that makes jobs, each on its own
  # (one series' problem is reported and the rest go on). Returns how many jobs were made.
  def self.make_all_due!
    where(stopped_at: nil).where(quote_id: Quote.where(status: "approved").select(:id)).includes(:quote).find_each.sum do |series|
      series.make_due!.size
    rescue StandardError => e
      Rails.error.report(e, context: { business_id: series.business_id, job_series_id: series.id })
      series.record_failure!(e)
      0
    end
  end

  # A run that failed: the office hears once per run of failures (not every night), the quote's
  # history and its Visits card say so; the next run that works clears it.
  FAILURE_REASONS = { ActiveRecord::RecordInvalid => ->(error) { error.record.errors.full_messages.to_sentence } }.freeze

  def record_failure!(error)
    reason = FAILURE_REASONS.find { |klass, _| error.is_a?(klass) }&.last&.call(error).presence || "Something went wrong while booking its visits."
    reload
    first = failed_at.nil?
    update_columns(failed_at: failed_at || Time.current, failure: reason.first(250))
    return unless first

    QuoteEvent.record!(quote, :series_failed, by: nil, reason:)
    NotificationType.deliver("series_failed", business:, subject: quote,
                             title: "Visits for #{quote.number} couldn't be booked",
                             body: "#{reason} Open the quote to fix it; we'll try again tonight.",
                             path: Rails.application.routes.url_helpers.admin_quote_path(quote, anchor: "series"))
  rescue StandardError => e
    Rails.error.report(e, context: { job_series_id: id, recording_failure: true })
  end

  def failing? = failed_at.present?

  # The client's quote link stays alive while the series runs: a month past its last date, or for
  # one with no end, a month past what's been made.
  def link_expires_at(on = today)
    last = last_number && date_of(last_number)
    day = [ last || (on + HORIZON_DAYS), on ].max + 30
    business.local_time(day, "23:59")
  end

  private

  RULE = %w[frequency interval_months starts_on ends occurrences_count ends_on stopped_at stopped_after].freeze

  # planned_count and last_number, kept while the rule (and the stop) are unchanged.
  def counts
    key = attributes.values_at(*RULE)
    @counts = { key: } unless @counts && @counts[:key] == key
    @counts
  end

  def clear_failure!
    update_columns(failed_at: nil, failure: nil) if failed_at
  end

  def make_occurrences(today, by:)
    horizon = today + HORIZON_DAYS
    taken = taken_numbers
    cancelled = jobs.select { _1.status == "cancelled" }.map(&:occurrence).to_set
    made = []
    newly_missed = []
    upcoming_seen = false
    (1..MAX_COUNT).each do |number|
      break unless planned?(number)

      date = date_of(number)
      break if date > horizon && upcoming_seen

      upcoming_seen = true if date >= today && !skipped.include?(number) && !cancelled.include?(number)
      next if taken.include?(number)

      if date < today
        newly_missed << number
      else
        made << make_occurrence!(number, date, by:)
      end
    end
    [ made, newly_missed ]
  end

  # One job with the quote's lines and one visit on `date`, with the series' crew and time. Its
  # visit is booked without the client's "visit booked" email or the visit_scheduled automation.
  def make_occurrence!(number, date, by:)
    job = Job.for_occurrence(self, number)
    job.save!
    ClientEvent.record!(quote.client, :job_created, subject: job, by:, quote: quote.number, items: [], occurrence: number) # CLI-05
    quote.attachments.each { job.attachments.attach(_1.blob) }
    visit = job.visits.build(scheduled_on: date, timing:, start_time:, window_end_time:, duration_minutes:, created_by: by)
    visit.assignee_ids = crew.map(&:id)
    Visit.schedule_all!([ visit ], by:, notify_client: false, series: true)
    job
  rescue ActiveRecord::RecordNotUnique
    raise Refused, "Occurrence #{number} was made by another run."
  end

  # The history (the quote's activity): which jobs were made, what was held back, and whom the
  # crew lost (someone off the team isn't on new visits). The crew hear once per run.
  def record_made(made, by:)
    gone = crew_ids - crew.map(&:id)
    QuoteEvent.record!(quote, :series_jobs_made, by:, jobs: made.map { [ _1.number, visit_date(_1).iso8601 ] }, held_back: true,
                                                 left_off: User.where(id: gone).map(&:full_name))
    visits = made.flat_map(&:visits)
    team = crew
    return if team.empty? || visits.empty?

    dates = visits.size == 1 ? visits.first.when_label : "#{visits.size} visits from #{date_label(visits.first.scheduled_on)}"
    visits.first.notify_crew("visit_assigned", team, "You're on #{made.first.title.sub(/ \(\d+( of \d+)?\)\z/, "")}: #{dates}", by:)
  end

  # "Your schedule": one email when the series starts, listing the coming dates. The visits in it
  # count as emailed today, so one tomorrow doesn't also get a reminder today (VisitReminders).
  def send_schedule(made, by:)
    email = quote.client.primary_email&.value
    sender_ok = by ? by.can_send_to_clients? : business.owner&.can_send_to_clients?
    reason = if email.nil? then "the client has no email address"
    elsif !business.client_visit_email?("scheduled") then "visit booked emails are off in Settings"
    elsif !sender_ok then "emails to clients wait until the owner confirms their email address"
    end
    if reason
      QuoteEvent.record!(quote, :series_schedule_not_emailed, by:, reason:)
    else
      message = VisitMailer.send_later(:schedule, business:, to: email, kind: "visit_schedule", related: quote, series_id: id)
      QuoteEvent.record!(quote, :series_schedule_emailed, by:, to: email, email_message_id: message.id)
      now = Time.current.iso8601
      made.flat_map(&:visits).select { _1.status == "scheduled" }.each { _1.update_columns(client_told: _1.client_state.merge("emailed_at" => now)) }
    end
  end

  def keep_links_alive!(today)
    expires_at = link_expires_at(today)
    ClientLink.active.where(linkable: quote).where("expires_at IS NOT NULL AND expires_at < ?", expires_at).update_all(expires_at:)
  end

  def visit_date(job)
    visits = job.visits.to_a
    (visits.select(&:open?).min_by(&:scheduled_on) || visits.max_by(&:scheduled_on))&.scheduled_on || date_of(job.occurrence)
  end

  def clock_times_read
    errors.add(:start_time, "isn't a time") if start_time.present? && !ArrivalTiming::CLOCK.match?(start_time)
    errors.add(:window_end_time, "isn't a time") if window_end_time.present? && !ArrivalTiming::CLOCK.match?(window_end_time)
  end

  def crew_on_the_team
    return if crew_ids.blank? || !will_save_change_to_crew_ids?

    allowed = business.business_users.active.where(user_id: crew_ids).pluck(:user_id)
    errors.add(:base, "Only people on your team can be on the visits.") unless (crew_ids - allowed).empty?
  end
end
