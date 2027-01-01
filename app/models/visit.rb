# One trip to do a job's work (JOB-02), on one date: at a start time, in an arrival window
# ("arrive 8–10"), or anytime that day; with an estimated duration, the members going, and its
# own instructions. Times are entered as wall-clock times in the business's zone and stored in
# UTC; a visit's times are always on its own date there.
#
# Changes go through #reschedule!, #cancel!, #restore! and #complete!, which record who did
# what (VisitEvent) and update the job's status (Job#refresh_status!).
class Visit < ApplicationRecord
  include BusinessOwned
  include ArrivalTiming # JOB-02's times, shared with request follow-ups (CLI-07)
  include SitePhotos # JOB-04's photos, shared with request follow-ups (JOB-06)
  include OnTheWay # JOB-12

  STATUSES = %w[scheduled in_progress completed cancelled].freeze
  OPEN_STATUSES = %w[scheduled in_progress].freeze
  LABELS = { "scheduled" => "Scheduled", "in_progress" => "In progress", "completed" => "Completed", "cancelled" => "Cancelled" }.freeze
  # The reason on visits not started when their job was completed (JOB-09): shown as not needed
  # rather than cancelled (#496). Their cancel events say so (`by_job`), so a visit cancelled
  # with the same reason typed in still reads as cancelled.
  JOB_COMPLETED = "Job completed"

  MAX_DAYS = 31 # visits booked at once

  class NotOpen < StandardError; end
  class BadDates < ArgumentError; end

  belongs_to_business_record :job
  belongs_to :created_by, class_name: "User", optional: true

  def contact = job.contact # CAT-07: the job's location, for client pages and emails
  has_many :assignments, class_name: "VisitAssignment", inverse_of: :visit, dependent: :delete_all
  has_many :assignees, -> { order(:first_name, :last_name, :email) }, through: :assignments, source: :user
  has_many :events, -> { order(:occurred_at, :id) }, class_name: "VisitEvent", inverse_of: :visit, dependent: :delete_all
  has_many :notes, -> { order(:created_at, :id) }, class_name: "VisitNote", inverse_of: :visit, dependent: :delete_all # JOB-04
  has_many :time_entries, -> { order(:started_at, :id) }, dependent: :restrict_with_exception # JOB-11
  # JOB-04: photos from site, re-encoded without their metadata (phone photos carry GPS).
  has_many_attached :photos do |attachable|
    attachable.variant :thumb, resize_to_fill: [ 320, 320 ], preprocessed: true
    attachable.variant :web, resize_to_limit: [ 1600, 1600 ]
  end

  include StorageUsage::Cap # #625: new photos must fit the plan's storage

  MAX_PHOTOS = 30
  PHOTO_MAX_BYTES = 20.megabytes

  normalizes :instructions, with: ->(value) { value.to_s.strip.presence }
  normalizes :cancel_reason, with: ->(value) { value.to_s.squish.presence }

  validates :status, inclusion: { in: STATUSES }
  validates :instructions, length: { maximum: 2_000 }
  validates :client_note, length: { maximum: 1_000 } # JOB-05: for the client, in their emails and on their page
  validates :cancel_reason, length: { maximum: 200 }
  validate :assignees_are_members

  scope :open, -> { where(status: OPEN_STATUSES) }
  scope :scheduled, -> { where(status: "scheduled") }
  scope :in_order, -> { order(:scheduled_on, Arel.sql("visits.starts_at NULLS LAST"), :id) }
  scope :upcoming, ->(today) { open.where(scheduled_on: today..) }
  scope :unassigned, -> { where.missing(:assignments) } # #649

  # Members going, from the form's checkboxes (user ids). Checked against the business's
  # active members on validation.
  def assignee_ids=(ids)
    @assignee_ids = Array(ids).compact_blank.map(&:to_i).uniq
  end

  def assignee_ids = @assignee_ids || assignments.map(&:user_id)

  # The crew from the form isn't a column, so a reload forgets it too (ArrivalTiming forgets the times).
  def reload(...)
    @assignee_ids = nil
    super
  end

  # Whether the time, day, duration or crew differ from what's saved (what warnings are about).
  # JOB-03: the changes for a visit moved on the calendar, for reschedule!. `on` is the new day;
  # `at` a new start ("HH:MM", a window keeps its length); `from`/`to` move it from one person
  # to another (nil for nobody); `crew`, when given, is everyone going (an undo puts it back).
  def move_attributes(on:, at: nil, from: nil, to: nil, crew: nil)
    attributes = { scheduled_on: on, **moved_time_attributes(at) }
    ids = assignee_ids
    ids = crew.map(&:to_i).uniq if crew
    ids = ((ids - [ from ]) | [ to ]).compact if crew.nil? && from != to
    attributes[:assignee_ids] = ids unless ids.sort == assignee_ids.sort
    attributes
  end

  def when_or_crew_changed?
    (changes.keys & %w[scheduled_on timing starts_at window_ends_at duration_minutes]).any? ||
      (!@assignee_ids.nil? && @assignee_ids.sort != assignments.map(&:user_id).sort)
  end

  def status_label = LABELS.fetch(status)
  def open? = OPEN_STATUSES.include?(status)
  # Events from before `by_job` was recorded go by the reason alone.
  def ended_by_job?
    return false unless status == "cancelled" && cancel_reason == JOB_COMPLETED

    events.to_a.reverse.find { _1.kind == "cancelled" }&.data&.fetch("by_job", true) != false
  end

  # A new visit with its assignees, recorded and reflected in the job's status.
  def schedule!(by:, notify_client: true) = self.class.schedule_all!([ self ], by:, notify_client:).first

  # After a visit opens again (booked, restored, reopened), finishing the job's visits tells the
  # office again; until then it's told once.
  def reset_all_visits_done
    job.update_columns(ready_to_invoice_notified_at: nil) if job.ready_to_invoice_notified_at
  end

  # Several visits for one job at once (multi-day work: one visit per date), under one lock on
  # the job; the people going hear about them in one notification each.
  # series (JOB-10): made by a recurring quote's series: the timeline marks them so no NTF-04
  # visit_scheduled automation fires, and the series tells the crew once per run itself.
  def self.schedule_all!(visits, by:, notify_client: true, series: false)
    job = visits.first.job
    transaction do
      lock_crew(job.business, visits.flat_map(&:assignee_ids))
      job.with_lock do
        raise NotOpen, "#{job.number} is #{job.status_label.downcase}. Reopen it to change its visits." unless job.open?

        visits.each do |visit|
          visit.save!
          visit.sync_assignments
          VisitEvent.record!(visit, :scheduled, by:, to: visit.snapshot, crew: visit.crew_names, crew_ids: visit.assignees.map(&:id))
          ClientEvent.record!(job.client, :visit_scheduled, subject: visit, by:, when: visit.when_label(with_year: true), **({ series: true } if series).to_h) # CLI-05
          UsageEvent.record!("visit_scheduled", visit, client: job.client) # #615: its client is served
        end
        visits.first.reset_all_visits_done
        Funnel.reached!(job.business, :visit_scheduled, client: job.client) # #614
        job.refresh_status!
        visits.first.tell_client(notify_client, visits, by:)
      end
    end
    return visits if series

    crew = visits.flat_map { _1.assignees.to_a }.uniq
    dates = visits.size == 1 ? visits.first.when_label : "#{visits.size} days (#{visits.map { _1.scheduled_on.strftime("%b %-d") }.to_sentence}), #{visits.first.time_label}"
    visits.first.notify_crew("visit_assigned", crew, "You're on #{job.title} (#{job.number}): #{dates}", by:)
    visits
  end

  # The days to book from the form: the first day, then every day through a last day (skipping
  # days the business is closed, if asked) and other days picked one by one. Stops one past
  # MAX_DAYS (so "too many" can be reported) however far away the last day is. Raises
  # BadDates for a last day before the first.
  def self.plan_dates(first, through: nil, extra: [], skip_closed: false, hours: nil)
    first = parse_date(first) or return []
    last = parse_date(through)
    raise BadDates, "The last day is before the first." if last && last < first

    dates = [ first ]
    day = first + 1
    while last && day <= last && dates.size <= MAX_DAYS
      dates << day unless skip_closed && hours && !hours.open_on?(day)
      day += 1
    end
    dates += Array(extra).first(MAX_DAYS + 1).filter_map { parse_date(_1) }
    dates.uniq.sort.first(MAX_DAYS + 1)
  end

  # Only YYYY-MM-DD, as date fields send (Date.parse would read "Nov" as Nov 1).
  def self.parse_date(value) = (Date.iso8601(value.to_s) if value.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)) rescue nil

  # Date, time, duration, crew or instructions changed; records what changed and who changed it.
  # A change to the crew alone still changes the visit's row, so lock_version catches a stale form.
  def reschedule!(attributes, by:, notify_client: true)
    under_job_lock(crew: attributes[:assignee_ids] || attributes["assignee_ids"]) do
      lock!
      raise NotOpen, "This visit is #{status_label.downcase}." unless open?

      before, before_crew, before_duration = snapshot, assignees.to_a, duration_minutes
      assign_attributes(attributes)
      crew_changed = !@assignee_ids.nil? && @assignee_ids.sort != before_crew.map(&:id).sort
      self.updated_at = Time.current if crew_changed && !changed?
      details = (changes.keys & %w[duration_minutes instructions])
      save!
      sync_assignments
      after_crew = assignees.reload.to_a
      moved = snapshot.except("when") != before.except("when")
      VisitEvent.record!(self, :rescheduled, by:, from: before, to: snapshot) if moved
      clear_on_the_way if moved # JOB-12: the client's told the new time instead (JOB-05)
      tell_client(notify_client, by:) if moved
      update_columns(reminder_sent_at: nil) if reminder_sent_at && before["on"] != scheduled_on.iso8601 # a new day gets its own reminder
      added, removed = after_crew - before_crew, before_crew - after_crew
      if added.any? || removed.any?
        VisitEvent.record!(self, :reassigned, by:, added: added.map(&:full_name), removed: removed.map(&:full_name),
                                               added_ids: added.map(&:id), removed_ids: removed.map(&:id))
      end
      VisitEvent.record!(self, :updated, by:, changed: details, duration_from: before_duration, duration_to: duration_minutes) if details.any?

      # #583 (R3-17): who hears about the change of crew, for the page to say so
      told = notify_crew("visit_assigned", added, "You're on #{job.title} (#{job.number}): #{when_label}", by:)
      told += notify_crew("visit_changed", removed, "You're no longer on #{job.title} (#{job.number}) on #{before["when"].sub(/, #{business.today.year} ·/, " ·")}", by:,
                  path: Rails.application.routes.url_helpers.admin_my_day_path) # the visit isn't theirs to open any more
      @crew_told = told.map(&:full_name)
      if moved || details.any?
        what = details.map { { "duration_minutes" => "duration", "instructions" => "instructions" }.fetch(_1) }.to_sentence
        title = moved ? "Moved: #{job.title} (#{job.number}) is now #{when_label}" : "New #{what}: #{job.title} (#{job.number}), #{when_label}"
        notify_crew("visit_changed", after_crew - added, title, by:, body: (instructions if details.include?("instructions")))
      end
    end
  end

  # Cancelling the last open visit of a job whose other visits were done also means its visits
  # are all done.
  def cancel!(by:, reason: nil, notify_client: true)
    under_job_lock do
      lock!
      finish!("cancelled", by:, reason:)
      notify_all_visits_done(by:, last: "cancelled the last open visit") if job.all_visits_done?
      tell_client(notify_client, by:)
    end
  end

  def restore!(by:, notify_client: true)
    under_job_lock do
      lock!
      raise NotOpen, "This visit isn't cancelled." unless status == "cancelled"

      update!(status: "scheduled", cancelled_at: nil, cancel_reason: nil)
      VisitEvent.record!(self, :restored, by:)
      reset_all_visits_done
      update_columns(reminder_sent_at: nil)
      tell_client(notify_client, by:)
      notify_crew("visit_assigned", assignees.to_a, "Back on: #{job.title} (#{job.number}), #{when_label}", by:)
    end
  end

  # Adds one photo from site (SitePhotos). Returns an error sentence, or nil.
  def add_photo(file, by:) = add_site_photo(photos, file, by:, max: MAX_PHOTOS, max_bytes: PHOTO_MAX_BYTES,
                                                              full: "This visit already has the most photos it can (#{MAX_PHOTOS}).")

  # On site (JOB-04): the person going starts the visit.
  def start!(by:)
    under_job_lock do
      lock!
      raise NotOpen, "This visit is #{status_label.downcase}." unless status == "scheduled"

      update!(status: "in_progress", started_at: Time.current)
      clear_on_the_way
      VisitEvent.record!(self, :started, by:)
    end
  end

  # Done (staff from the job page; the people going from their day view, JOB-04). Completing a
  # job's last open visit tells the office its visits are all done (the job itself waits for
  # the office's Complete, JOB-09).
  def complete!(by:)
    under_job_lock do
      lock!
      finish!("completed", by:)
      notify_all_visits_done(by:, last: "completed the last visit") unless job.visits.open.exists?
    end
  end

  # A visit completed by mistake can be reopened the same day (by the business's clock).
  def reopenable? = status == "completed" && job.open? && completed_at && completed_at.in_time_zone(place.time_zone).to_date == place.today

  def reopen!(by:)
    under_job_lock do
      lock!
      raise NotOpen, "Only a visit completed today can be reopened." unless reopenable?

      update!(status: started_at ? "in_progress" : "scheduled", completed_at: nil)
      VisitEvent.record!(self, :reopened, by:)
      ClientEvent.record!(job.client, :visit_reopened, subject: self, by:) # CLI-05
      reset_all_visits_done
    end
  end

  # Ends an open visit as completed or cancelled. Callers hold the job's and the visit's locks
  # (Job#complete! and #cancel! lock their open visits up front, and tell the crew once
  # themselves rather than per visit).
  # by_job: closed by completing the job (#496).
  def finish!(status, by:, reason: nil, notify: true, by_job: false)
    raise NotOpen, "This visit is already #{status_label.downcase}." unless open?

    clear_on_the_way
    TimeTracking.stop_visits!(job, [ self ], by:) # JOB-11: completing (or cancelling) stops everyone's timer on it
    if status == "completed"
      update!(status:, completed_at: Time.current)
      VisitEvent.record!(self, :completed, by:)
      ClientEvent.record!(job.client, :visit_completed, subject: self, by:) # CLI-05
    else
      update!(status:, cancelled_at: Time.current, cancel_reason: reason)
      VisitEvent.record!(self, :cancelled, by:, reason: cancel_reason, by_job:)
      ClientEvent.record!(job.client, :visit_cancelled, subject: self, by:, when: when_label(with_year: true), by_job:) # CLI-05
      notify_crew("visit_cancelled", assignees.to_a, "Cancelled: #{job.title} (#{job.number}), #{when_label}", by:, body: cancel_reason) if notify
    end
  end

  # NTF-02: tells the people going (not whoever made the change). The notification opens the
  # job for those who can see jobs, and the visit in their day view (JOB-04) for everyone else.
  # Returns the people it notifies: active members whose role gets the type (as NotificationType's
  # own recipients), so a page can say who was told.
  def notify_crew(kind, users, title, by:, body: nil, path: nil)
    users = Array(users).reject { _1.id == by&.id }
    return [] if users.empty?

    body ||= crew_brief if kind == "visit_assigned" # #588: who, where and what to know, with the day in the title
    type = NotificationType.fetch(kind)
    members = business.business_users.active.where(user: users).select { NotificationType.allowed?(_1, type) }
    paths = Rails.application.routes.url_helpers
    office = members.select { _1.can?(:office) }.map(&:user_id)
    users.partition { office.include?(_1.id) }.zip([ paths.admin_job_path(job), path || paths.admin_my_visit_path(self) ]).each do |group, path|
      NotificationType.deliver(kind, business:, subject: self, actor: by, to: group, title:, body:, path:) if group.any?
    end
    told = members.map(&:user_id)
    users.select { told.include?(_1.id) }
  end

  # #588 (R3-29): what the crew need from an assignment notice: the client, the address and the
  # visit's notes (else the job's), the day and time being in its title. Notices are one line.
  def crew_brief
    notes = instructions.presence || job.instructions
    [ "Client: #{job.client.display_name}", ("Address: #{job.property.one_line}" if job.property),
      ("Notes: #{notes.squish}" if notes) ].compact.join(" · ")
  end

  # JOB-04: the office hears that a job's visits are all done, once until a visit opens again,
  # with the next step: completing the job, which bills it (#496). The kind and the column keep
  # their first name ("ready to invoice"): members' email choices are stored under it.
  def notify_all_visits_done(by:, last:)
    return if job.ready_to_invoice_notified_at

    job.update_columns(ready_to_invoice_notified_at: Time.current)
    NotificationType.deliver("job_ready_to_invoice", business:, subject: job, actor: by,
                             title: "All visits on #{job.number} are done. Complete the job to bill it.",
                             body: "#{job.title}: #{by&.full_name || "the crew"} #{last}.",
                             path: Rails.application.routes.url_helpers.admin_job_path(job))
  end

  # JOB-05: what the client would be told about this visit: booked (and when) or cancelled.
  def client_state
    { "state" => status == "cancelled" ? "cancelled" : "booked", "when" => when_label, "on" => scheduled_on.iso8601,
      "timing" => timing, "starts_at" => starts_at&.utc&.iso8601, "window_ends_at" => window_ends_at&.utc&.iso8601 }
  end

  # Whether the client has been told about the visit as it is now ("when" is only the label).
  def client_up_to_date? = client_told&.except("when", "emailed_at") == client_state.except("when")

  # What the client would be told about it now: "scheduled", "changed", "cancelled", or nil when
  # they already know (a change undone, or a cancelled visit they never heard of).
  def client_change_kind = change_kind_since(client_told)

  # NTF-09: over, or too late to be news: done or under way, or its arrival time has passed.
  def too_late_to_text?
    last = window_ends_at || starts_at
    !status.in?(%w[scheduled cancelled]) || (last ? last.past? : scheduled_on < time_zone.today)
  end

  # NTF-09: the same, for a client with no email, from what they were last texted.
  def text_change_kind = change_kind_since(texted)

  def change_kind_since(told)
    if status == "cancelled" then "cancelled" if told&.dig("state") == "booked"
    elsif told.nil? || told["state"] == "cancelled" then "scheduled"
    elsif told.except("when", "emailed_at", "at") != client_state.except("when") then "changed"
    end
  end

  # After a change the client should hear about: their email goes out shortly, with the job's
  # other changes. When staff chose not to tell them (or can't email clients yet, ACC-01, or the
  # client has no email), this is what the client knows, unless an email about an earlier change
  # is already on its way: then that email carries the visit as it is now, rather than the
  # earlier change being lost.
  def tell_client(notify_client, visits = [ self ], by: nil)
    offer_text(notify_client, visits)
    sender_ok = by.nil? || by.can_send_to_clients?
    # #289: only queue an email the business sends (its visit emails can be off, kind by kind).
    wanted = visits.any? { (kind = _1.client_change_kind) && business.client_visit_email?(kind) }
    if notify_client && sender_ok && job.client.primary_email && wanted
      job.queue_client_notice!
    elsif job.client_notice_due_at.nil?
      visits.each { _1.update_columns(client_told: _1.client_state) }
    end
  end

  # NTF-09: with no email for the client, a change of a kind the business tells clients about waits in Texts to
  # send until someone opens or skips it. Any other (or one staff chose not to mention, or one that's emailed)
  # is taken as known, unless earlier news is still waiting: that text will carry the visit as it is now.
  def offer_text(notify_client, visits)
    unemailed = job.client.emails.empty?
    visits.each do |visit|
      kind = visit.text_change_kind
      if unemailed && notify_client && kind && business.client_visit_email?(kind) then visit.update_columns(text_wanted_at: Time.current)
      elsif !unemailed || kind.nil? || visit.text_wanted_at.nil? then visit.update_columns(text_wanted_at: nil, texted: visit.client_state)
      end
    end
  end
  private :offer_text

  # The client's page for this visit (PLT-12): one link per visit, kept alive until a month
  # after the visit's day, wherever it moves.
  def client_link!
    expires_at = business.local_time(scheduled_on + 30, "23:59")
    link = ClientLink.active.where(linkable: self).order(:id).last
    return ClientLink.issue!(self, expires_at:) unless link

    link.update!(expires_at:) if link.expires_at && link.expires_at < expires_at
    link
  end

  def client_page_visible? = true
  def client_link_partial = "client/visits/visit"

  # ACC-09: who clients may be shown, on cards and in messages about this visit: its assignees
  # who are active in the business and have a first name, and only while the business shows team
  # profiles. (Deactivated members keep their profile for staff, and are never shown to clients.)
  def client_team
    return [] unless business.show_team_profiles?

    Tenancy.with_business(business) do
      business.business_users.active.with_attached_photo.includes(:user).where(user_id: assignments.select(:user_id))
              .select(&:client_first_name).sort_by { [ _1.client_first_name.downcase, _1.id ] }
    end
  end

  # The user ids that client cards and messages about this visit show now: JOB-12's "On the way"
  # card (the latest sender and who's going with them). A client can only load the photo of
  # someone listed (Client::TeamPhotosController).
  def client_team_card_user_ids = on_the_way? ? on_the_way_team.map(&:user_id) : []

  # JOB-12: who the "On the way" card and email name: the client team (ACC-09), the latest
  # sender first. None (so the business's name) with team profiles off, or when the sender is
  # deactivated or has no first name.
  def on_the_way_team
    team = client_team
    sender = team.find { _1.user_id == on_the_way_by_id } or return []

    [ sender, *(team - [ sender ]) ]
  end

  def client_team_shown
    ids = client_team_card_user_ids
    ids.empty? ? [] : client_team.select { ids.include?(_1.user_id) }
  end

  def crew_names = assignees.map(&:full_name)

  # After reschedule!: the people added to or taken off the crew who were notified ("Ana and
  # Ben were notified."), or nil when the crew didn't change.
  def crew_told_sentence
    return if @crew_told.blank?

    "#{@crew_told.to_sentence} #{@crew_told.one? ? "was" : "were"} notified."
  end

  # #583: the memberships of the people being put on visits, share-locked before the job (the order
  # BusinessUser#deactivate! takes too: its membership, then each visit's job), so someone being
  # deactivated can't be booked onto a visit that their deactivation then misses.
  def self.lock_crew(business, ids)
    ids = Array(ids).compact_blank.map(&:to_i)
    BusinessUser.where(business_id: business.id, user_id: ids).order(:id).lock("FOR SHARE").pluck(:id) if ids.any?
  end

  # Called by schedule_all! for each visit it saves.
  def sync_assignments
    return if @assignee_ids.nil?

    current = assignments.map(&:user_id)
    assignments.where(user_id: current - @assignee_ids).delete_all
    (@assignee_ids - current).each { assignments.create!(user_id: _1) }
    assignments.reset
    assignees.reset
    @assignee_ids = nil
  end

  private

  # Every change takes the job's lock, then the visit's (the order Job#complete! uses, so the two
  # can't deadlock), checks the job is still open, and saves the change, its history and the
  # job's status together.
  def under_job_lock(crew: nil)
    self.class.transaction do
      self.class.lock_crew(business, crew)
      job.with_lock do
        raise NotOpen, "#{job.number} is #{job.status_label.downcase}. Reopen it to change its visits." unless job.open?

        yield
        job.refresh_status!
      end
    end
    self
  end

  # CAT-07: visits keep the time of their job's location (its zone; the business's for the main
  # one). With one location there's nothing to look up.
  def place
    return business if business.nil? || !business.multiple_locations?

    location = Tenancy.with_business(business) { job&.location }
    location.nil? || location.primary? ? business : location
  end
  public :place # JOB-11: whose hours end a timer's day

  # Active members, or someone already on this visit (kept even after they're deactivated).
  def assignees_are_members
    return if @assignee_ids.nil? || @assignee_ids.empty?

    allowed = business.business_users.active.where(user_id: @assignee_ids).pluck(:user_id) + (persisted? ? assignments.pluck(:user_id) : [])
    errors.add(:base, "Only people on your team can be assigned.") unless (@assignee_ids - allowed).empty?
  end
end
