# Work the business has committed to do (JOB-01): for one client, usually at one of their
# properties. A job is made from an approved quote (its client, property, line items, internal
# notes and files are copied, and the two are linked) or from scratch for work agreed by phone.
#
# Status: Unscheduled, Scheduled and In progress follow the job's visits (JOB-02); Completed
# and Cancelled are set by staff, and a job can be reopened. Totals come from
# Pricing::DocumentTotals; the *_cents columns are a cache for lists, refreshed on every save.
class Job < ApplicationRecord
  include BusinessOwned
  include AtLocation # CAT-07
  include PricedDocument
  include PoReference # #656

  STATUSES = %w[unscheduled scheduled in_progress completed cancelled].freeze
  OPEN_STATUSES = %w[unscheduled scheduled in_progress].freeze
  LABELS = { "unscheduled" => "Unscheduled", "scheduled" => "Scheduled", "in_progress" => "In progress",
             "completed" => "Completed", "cancelled" => "Cancelled" }.freeze

  class NotOpen < StandardError; end
  # #495: the quote names no property and the client has several, so someone has to choose.
  # A NotOpen on purpose: the approval hook, the "Make a job" automation and Create job all rescue
  # NotOpen, so this one is skipped or shown, never raised past them.
  class NeedsProperty < NotOpen; end

  belongs_to_business_record :client
  belongs_to_business_record :property, optional: true
  belongs_to_business_record :quote, optional: true
  belongs_to_business_record :service_request, optional: true # #621: made from a request, with Quotes off
  # JOB-10: occurrence N of a recurring quote's series ("Mow the lawn (3 of 12)").
  belongs_to :series, class_name: "JobSeries", optional: true, inverse_of: :jobs
  has_one :anchored_series, class_name: "JobSeries", foreign_key: :anchor_job_id, inverse_of: :anchor_job, autosave: false # JOB-13: saved by the series (start_for_job!)
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :completed_by, class_name: "User", optional: true
  belongs_to :cancelled_by, class_name: "User", optional: true
  has_many :line_items, -> { order(:position, :id) }, class_name: "JobLineItem", inverse_of: :job, dependent: :delete_all
  has_many :email_messages, as: :related, dependent: :nullify # JOB-05: what the client was sent
  has_many :visits, inverse_of: :job, dependent: :restrict_with_exception # JOB-02
  after_update :keep_visit_clock_times, if: :saved_change_to_location_id? # CAT-07
  # PAY-01: one or more (progress billing). PAY-06: through invoice_jobs, as a quote's invoice can
  # bill several jobs.
  has_many :invoice_jobs, dependent: :restrict_with_exception
  has_many :invoices, through: :invoice_jobs
  has_many :claims, class_name: "JobClaim", inverse_of: :job, dependent: :restrict_with_exception # JOB-09: its share of the quote
  has_many :work_entries, -> { order(:created_at, :id) }, inverse_of: :job, dependent: :restrict_with_exception # JOB-09
  has_many :time_entries, -> { order(:started_at, :id) }, dependent: :restrict_with_exception # JOB-11
  accepts_nested_attributes_for :line_items, allow_destroy: true, reject_if: :blank_new_line?

  MAX_LINES = 100
  has_many_attached :attachments do |attachable|
    attachable.variant :web, resize_to_limit: [ 640, 640 ], preprocessed: true
  end
  include StorageUsage::Cap # #625: new files must fit the plan's storage


  normalizes :title, with: ->(value) { value.to_s.squish }
  normalizes :instructions, :internal_notes, with: ->(value) { value.to_s.strip.presence }
  normalizes :cancel_reason, with: ->(value) { value.to_s.squish.presence }

  validates :number, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :title, presence: true, length: { maximum: 120 }
  validates :instructions, :internal_notes, length: { maximum: 5_000 }
  validates :cancel_reason, length: { maximum: 200 }
  validate(if: -> { @lines_assigned }) { errors.add(:base, "A job can have at most #{MAX_LINES} items.") if line_items.reject(&:marked_for_destruction?).size > MAX_LINES }
  validate :keeps_billed_lines, if: -> { @lines_assigned }
  # #507: a save that changes a quote's job's money (lines, tax, discount, status, its cached
  # totals) takes the quote's lock first (JOB-09's order: quote, jobs, lines), then works its
  # siblings' cached totals out again, as its quantities and tax move their shares by a cent.
  before_save :lock_quote_for_money, if: -> { quote_id && money_changing? }
  after_save(if: -> { @money_changed }) do
    @money_changed = false
    Job.refresh_values!(quote)
  end
  # A change to the lines alone still changes the job's row, so its lock_version is checked
  # (and the lines saved) only if nobody else saved the job since the form was opened.
  before_save { self.updated_at = Time.current if !new_record? && line_items.any? { _1.changed_for_autosave? } && !changed? }
  validate { errors.add(:property, "must be one of this client's properties") if property && client && property.client_id != client.id }
  # Where the work happens: required once the client has a property (JOB-04 shows the crew the address).
  validate { errors.add(:property, "is needed: choose where the work happens") if property.nil? && client&.properties&.any? }
  validate { errors.add(:client, "is archived") if client&.archived? && (new_record? || will_save_change_to_client_id?) }

  before_validation :assign_number_and_defaults, on: :create
  before_validation(on: :create) { self.po_reference ||= quote&.po_reference } # #656
  before_save :lock_quote_work, if: -> { quote_id && persisted? }
  after_save { @quote_lines = nil }
  # Prices typed into a new job's lines need its currency before it's saved.
  after_initialize { self.currency ||= (business || Current.business)&.currency_code if new_record? }

  scope :unfinished, -> { where(status: OPEN_STATUSES) }

  # The list's tabs. "Needs scheduling" is the approved-but-unscheduled shortcut.
  FILTERS = { "open" => "Not finished", "unscheduled" => "Needs scheduling", "scheduled" => "Scheduled", "in_progress" => "In progress",
              "completed" => "Completed", "to_invoice" => "Ready to invoice", "cancelled" => "Cancelled", "all" => "All" }.freeze

  # #654: where its visits go: its property, else the client's billing or only one.
  def site_property = property || client&.visit_property

  # INS-01: finished, and not billed yet: no invoice that went out (a draft or a void one doesn't
  # count) for the job, or for the quote it came from. PAY-06: a job from a quote
  # stays until each of its lines has a final bill on an invoice that went out, so another job's
  # invoice from the same quote doesn't hide it, and a job with no lines left counts as billed.
  def self.ready_to_invoice
    sent = Invoice.where.not(status: "void").where.not(sent_at: nil).select(:id)
    billed = InvoiceLineItem.final_bills.where(invoice_id: sent).where.not(job_line_item_id: nil).select(:job_line_item_id)
    unbilled = JobLineItem.where("job_line_items.job_id = jobs.id").where.not(id: billed)
    where(status: "completed").where("(jobs.quote_id IS NULL AND jobs.id NOT IN (:invoiced)) OR (jobs.quote_id IS NOT NULL AND EXISTS (:unbilled))",
                                     invoiced: InvoiceJob.where(invoice_id: sent).select(:job_id), unbilled:)
  end

  def self.filtered(filter)
    case filter
    when "all" then all
    when "open" then unfinished
    when "to_invoice" then ready_to_invoice
    else where(status: filter)
    end
  end

  # How many jobs each tab holds, from one grouped count.
  def self.filter_counts
    by_status = unscope(:order).group(:status).count
    FILTERS.keys.to_h do |key|
      [ key, case key
             when "all" then by_status.values.sum
             when "open" then by_status.values_at(*OPEN_STATUSES).compact.sum
             when "to_invoice" then ready_to_invoice.count
             else by_status.fetch(key, 0)
             end ]
    end
  end

  # By number, title (accents ignored, #494), or the client's name, email or phone.
  def self.search(query)
    query = query.to_s.strip
    return all if query.empty?

    where("jobs.number ILIKE ?", "%#{sanitize_sql_like(query)}%")
      .or(where(SearchFolding.matches(arel_table[:title], query)))
      .or(where(client_id: Client.search(query).select(:id)))
  end

  # JOB-09: a job for an approved quote's work. `picks` ({ quote line id => quantity }) is what
  # the picker ticked; without it the job takes everything still to do (the automatic job on
  # approval and NTF-04). It's refused when nothing is left, or when a line hasn't that much to
  # do, naming the jobs that hold it. `token` is the picker's: sending the same picker again opens
  # the job it made, or the picker again if that job was cancelled.
  def self.from_quote!(quote, by: nil, picks: nil, token: nil, property: nil)
    transaction(requires_new: true) do # a savepoint: a failure here can't spoil a surrounding approval
      lines = QuoteWork.lock!(quote.id)
      quote.reload
      raise NotOpen, "Only an approved quote becomes a job." unless quote.status == "approved"
      raise NotOpen, RECURRING_MAKES_JOBS if quote.recurring? # JOB-10: its series makes them
      if token.present? && (made = quote.jobs.find_by(picker_token: token))
        raise NotOpen, "#{made.number}, made from this picker, was cancelled. Choose the work again." if made.status == "cancelled"

        next made
      end

      taken = pick_list(quote, lines, picks)
      job = build_for_quote(quote, taken, by:, token: token.presence, property:)
      job.save!
      taken.each { |line, quantity, job_line| QuoteWork.claim!(job, line, quantity, job_line:) }
      # CLI-05 (QTE-09): which services the job took.
      ClientEvent.record!(quote.client, :job_created, subject: job, by:, quote: quote.number, items: taken.map { |line, quantity| Quote.work_item(line, quantity) })
      refresh_values!(quote) # #507: its Value (and its siblings') counts the quote's discount shares, read through the claims
      quote.attachments.each { job.attachments.attach(_1.blob) }
      quote.association(:jobs).reset # the caller's quote now has it
      job.take_cached_totals! # returns it, as refreshed (a reload would forget it's new, which the picker reads)
    end
  rescue ActiveRecord::RecordNotUnique
    quote.reload
    (token.present? && quote.jobs.find_by(picker_token: token)) || raise
  end

  # [quote line, quantity] for each line a new job (or more of an open one) takes, in quote order.
  def self.pick_list(quote, lines, picks)
    ordered = lines.values.sort_by { [ _1.position, _1.id ] }
    taken = if picks.nil?
      ordered.select { _1.to_do_quantity.positive? || _1.quantity.to_d.zero? }.map { [ _1, _1.to_do_quantity ] }
    else
      wanted = picks.to_h.transform_keys(&:to_i)
      ordered.filter_map { |line| (quantity = wanted[line.id]) && [ line, quantity.to_d ] }.select { _2.positive? }
    end
    if taken.empty? && !(picks.nil? && lines.empty?) # a quote without lines still makes a job, as before
      holders = quote.jobs.where.not(status: "cancelled").pluck(:number)
      raise NotOpen, picks.nil? && holders.any? ? "Everything on quote #{quote.number} is already in #{holders.to_sentence}." : "Choose at least one line to do."
    end
    taken.each { |line, quantity| QuoteWork.check_quantity!(line.name, quantity) } # #587
    taken.each { |line, quantity| raise QuoteWork::Refused, QuoteWork.refusal(line, quantity) if quantity > line.to_do_quantity }
    taken
  end

  # The job, its lines copied with what it takes. Jobs carry no fixed discount, the quote's
  # or a line's (PAY-08 shares them on invoices); a percent discount is copied as before.
  # #495 (owner, 2026-12-01): the quote's property, else the one chosen in the picker, else the
  # client's only one; with several and none chosen it's refused (NeedsProperty), never guessed.
  def self.build_for_quote(quote, taken, by:, token:, property: nil)
    clients = quote.client.properties
    property = quote.property || property || (clients.first if clients.one?)
    if property.nil? && clients.many?
      raise NeedsProperty, "Choose the property this job is for."
    end

    discount = quote.discount_kind == "amount" ? {} : { discount_kind: quote.discount_kind, discount_percent: quote.discount_percent, discount_amount_cents: quote.discount_amount_cents }
    job = new(client: quote.client, property:, quote:, created_by: by, currency: quote.currency,
              title: title_for(quote, taken), picker_token: token, internal_notes: quote.internal_notes,
              tax_rates: quote.tax_rates, prices_include_tax: quote.prices_include_tax, **discount)
    taken.each_with_index do |(line, quantity), index|
      job_line = job.line_items.build(line.attributes.slice(*JobLineItem::COPIED).merge("quantity" => quantity, "position" => index))
      job_line.name = "Item" if job_line.name.blank?
      job_line.set_discount(nil, nil) if job_line.discount_kind == "amount"
      taken[index] << job_line
    end
    job
  end

  RECURRING_MAKES_JOBS = "This quote repeats: its series makes a job for each visit.".freeze

  # JOB-10: occurrence `number` of a series, unsaved: the quote's lines at full quantities with
  # their discounts, and the quote's own discount (fixed ones included, in full: each occurrence is
  # billed on its own). Nothing is claimed (JOB-09): every occurrence takes the same lines.
  def self.for_occurrence(series, number)
    return from_template(series, number) unless series.quote

    quote = series.quote
    clients = quote.client.properties
    job = new(client: quote.client, property: quote.property || (clients.first if clients.one?), quote:, series:, occurrence: number,
              currency: quote.currency, internal_notes: quote.internal_notes, tax_rates: quote.tax_rates, prices_include_tax: quote.prices_include_tax,
              discount_kind: quote.discount_kind, discount_percent: quote.discount_percent, discount_amount_cents: quote.discount_amount_cents,
              title: series.job_title(number, title_for(quote, quote.line_items.map { [ _1, _1.quantity.to_d ] })))
    quote.line_items.each_with_index do |line, index|
      job_line = job.line_items.build(line.attributes.slice(*JobLineItem::COPIED).merge("position" => index))
      job_line.name = "Item" if job_line.name.blank?
    end
    job
  end

  # JOB-13: whether its Repeat card shows. With Quotes off (a quote repeats otherwise), on a job
  # that isn't a quote's or a series', and has no visits yet: the series books them.
  def repeatable?
    !business.quotes_on? && quote_id.nil? && series_id.nil? && open? && (new_record? || (anchored_series.nil? && visits.where.not(status: "cancelled").none?))
  end

  # JOB-13: occurrence `number` of a job's series, unsaved, from its copy of the first job's work.
  def self.from_template(series, number)
    work = series.template
    property = series.client.properties.find_by(id: work["property_id"])
    location = series.business.locations.find_by(id: work["location_id"])
    job = new(business: series.business, client: series.client, property:, location:, series:, occurrence: number,
              **work.slice(*(JobSeries::TEMPLATE_JOB - %w[title property_id location_id])), title: series.job_title(number, work["title"].to_s))
    Array(work["lines"]).each { job.line_items.build(_1.slice(*JobLineItem::COPIED)) }
    job
  end

  # The quote's title when the job takes everything, else its lines: "Tree removal (6 of 10)".
  def self.title_for(quote, taken)
    whole = taken.size == quote.line_items.size && taken.all? { |line, quantity| quantity == line.quantity.to_d }
    title = (quote.title.presence if whole) ||
            taken.map { |line, quantity| quantity == line.quantity.to_d ? line.name : "#{line.name} (#{QuoteWork.number(quantity)} of #{QuoteWork.number(line.quantity)})" }.join(", ").presence ||
            quote.line_items.first&.name.presence || "Work for #{quote.client.display_name}"
    title.truncate(120, separator: " ")
  end

  # JOB-09: more to-do work from its quote on this open job: a line it already has grows, others
  # are added. Refused as from_quote! is.
  def add_from_quote!(picks)
    raise NotOpen, "#{number} isn't from a quote." unless quote
    raise NotOpen, RECURRING_MAKES_JOBS if quote.recurring? # JOB-10: occurrences don't claim

    transaction do
      lines = QuoteWork.lock!(quote_id, jobs: [ self ])
      reload
      raise NotOpen, "#{number} is #{status_label.downcase}. Reopen it to add work." unless open?

      position = line_items.maximum(:position).to_i
      Job.pick_list(quote, lines, picks).each do |line, quantity|
        claim = claims.find_by(quote_line_item: line)
        job_line = claim&.job_line_item
        if job_line
          job_line.update_columns(quantity: job_line.quantity.to_d + quantity, updated_at: Time.current)
        else # a new line; an old claim without a line (from before JOB-09) gets one for all it holds
          held = claim ? claim.quantity.to_d : 0
          job_line = line_items.create!(line.attributes.slice(*JobLineItem::COPIED).merge("quantity" => held + quantity, "position" => position += 1, "name" => line.name.presence || "Item"))
          job_line.set_discount(nil, nil) if job_line.discount_kind == "amount"
          job_line.save! if job_line.changed?
        end
        QuoteWork.claim!(self, line, quantity, job_line:)
      end
      line_items.reset
      forget_values
      save!
      Job.refresh_values!(quote) # #507: more of the quote's work moves its siblings' shares
    end
  end

  def status_label = LABELS.fetch(status)
  def open? = OPEN_STATUSES.include?(status)

  # Status changes take the row lock and look again, so two people pressing at once (or a visit
  # changing it, JOB-02) can't both win.
  # Finishing a job finishes its visits too (JOB-02). #643: `visit_choices` ({ visit id => "done" or
  # "not_needed" }) is the Complete dialog's choice; by default a visit under way or dated today or
  # earlier is done (finished now, with no start time if nobody tapped Start), and a later one is
  # not needed (cancelled, "Not needed: job completed", #496). Cancelling a job cancels all its open visits.
  # Completing a job doesn't email the client about visits it cancels (the work is done); they
  # simply count as what the client knows.
  #
  # JOB-09: completing confirms what was done (`done`: { job line id =>
  # quantity }, else each line's logged total, else what it booked); it's final. Lines added on
  # site without a price get one first (`prices`: { job line id => amount }; $0 typed on purpose).
  # #643: `hours` ({ job line id => hours }): the hourly lines' figures (TimeTracking.hours_at_completion!).
  def complete!(by:, notify_client: false, done: nil, prices: nil, confirm_large: false, visit_choices: nil, hours: nil)
    under_quote_lock do
      raise NotOpen, "#{number} is already #{status_label.downcase}." unless open?

      price_site_lines!(prices.to_h.transform_keys(&:to_i))
      TimeTracking.stop_visits!(self, visits.open.to_a, by:) # JOB-11: the time counts (the visits' locks come later)
      typed = TimeTracking.hours_at_completion!(self, hours.to_h.transform_keys(&:to_i), by:) # #643: hourly lines' hours, as office time
      confirmed, extra_hours = TimeTracking.for_completion(self, done_so_far.merge(done.to_h.transform_keys(&:to_i)).merge(typed))
      overrun = QuoteWork.confirm!(self, confirmed, quote_lines, confirm_large:)
      line_items.reset
      TimeTracking.completed!(self, extra_hours, overrun) # JOB-11: "Bill actual hours" past the estimate
      update!(status: "completed", completed_at: Time.current, completed_by: by)
      QuoteWork.refresh!(quote_id, by:) if quote_id # QTE-09: the quote may close
      offer_work_done!(by:, extras: overrun) if quote_id # QTE-10: overrun work and lines added on site
      ActiveRecord.after_all_transactions_commit { Automation.trigger("job_completed", self) } unless Current.automation_run # NTF-04
      choices = visit_choices.to_h
      ended = visits.open.lock.to_a.each do |visit|
        finished = choices.key?(visit.id) ? choices[visit.id] == "done" : visit_done_by_default?(visit)
        visit.finish!(finished ? "completed" : "cancelled", by:, reason: Visit::JOB_COMPLETED, notify: false, by_job: true)
      end
      tell_crew_job_ended(ended, "completed", by:)
      ended.find { _1.status == "cancelled" }&.tell_client(notify_client, ended, by:)
    end
  end

  # JOB-09: its quote lines are to do again (the claims are kept for a reopen).
  # QTE-09: `work` says what happens to them: "rebook" (back to to do, the default) or
  # "not_going_ahead" (dropped, with the optional note the client sees).
  CANCEL_WORK = %w[rebook not_going_ahead].freeze
  class UnknownCancelChoice < StandardError; end

  def cancel!(by:, reason: nil, notify_client: true, work: "rebook", note: nil)
    work = work.to_s.presence || "rebook"
    raise UnknownCancelChoice, "Choose what happens to the work." unless CANCEL_WORK.include?(work)

    under_quote_lock do
      raise NotOpen, "#{number} is already #{status_label.downcase}." unless open?

      lines = quote_lines # the quote's lines before the visits (the lock order)
      update!(status: "cancelled", cancelled_at: Time.current, cancelled_by: by, cancel_reason: reason)
      if quote_id
        QuoteWork.release!(self, lines)
        held = claims.sort_by(&:quote_line_item_id).select { _1.quantity.to_d.positive? }.map { [ lines.fetch(_1.quote_line_item_id), _1.quantity ] }
        QuoteWork.drop_released!(self, lines, note:) if work == "not_going_ahead"
        QuoteWork.refresh!(quote_id, by:)
      end
      # CLI-05 (QTE-09): what was freed or dropped (the cancel reason stays internal).
      ClientEvent.record!(client, :job_cancelled, subject: self, by:, work: (work if quote_id),
                                                  items: Array(held).map { |line, quantity| Quote.work_item(line, quantity) }, note: (note.to_s.strip.presence if work == "not_going_ahead"))
      ended = visits.open.lock.to_a.each { _1.finish!("cancelled", by:, reason: "Job cancelled", notify: false) }
      tell_crew_job_ended(ended, "cancelled", by:)
      ended.first&.tell_client(notify_client, ended, by:)
    end
  end

  # JOB-05: changes to a job's visits reach the client as one email, a few minutes after the
  # last of them, so a burst of edits (or a booking moved straight away) doesn't become several.
  CLIENT_NOTICE_DELAY = 3.minutes

  # #289: the visit email this job's waiting changes would send now, if any: the client has an
  # address and at least one change is of a kind the business sends. What the job page promises.
  def client_notice_pending?
    return false if client_notice_due_at.nil? || client.primary_email.nil?

    visits.where(status: %w[scheduled cancelled]).any? { (kind = _1.client_change_kind) && business.client_visit_email?(kind) }
  end

  def queue_client_notice!
    due = CLIENT_NOTICE_DELAY.from_now
    update_columns(client_notice_due_at: due)
    ids = [ business_id, id ]
    ActiveRecord.after_all_transactions_commit { VisitClientNoticeJob.set(wait_until: due).perform_later(*ids) }
  end

  # JOB-02: how long a visit should take, to start the form with: the catalog durations of its
  # items (times their quantities), else the business's industry default, else an hour.
  def suggested_visit_minutes
    from_items = visit_minutes_from_items
    minutes = from_items.positive? ? from_items : IndustryPreset.for(business.industry)&.default_visit_minutes || 60
    minutes.clamp(15, 8 * 60) # a starting point; a long job is usually more than one visit
  end

  def visit_minutes_from_items
    line_items.includes(:catalog_item).sum { (_1.catalog_item&.duration_minutes || 0) * _1.quantity.to_d }.round
  end

  # The people who were going on its upcoming visits hear once that they're off (not per visit).
  def tell_crew_job_ended(visits, how, by:)
    upcoming = visits.select { _1.status == "cancelled" && _1.scheduled_on >= business.today }
    crew = upcoming.flat_map { _1.assignees.to_a }.uniq
    return if crew.empty?

    upcoming.first.notify_crew("visit_cancelled", crew, "#{title} (#{number}) was #{how}: your #{upcoming.size == 1 ? "visit is" : "#{upcoming.size} visits are"} cancelled", by:)
  end

  # #643: what the Complete dialog ticks: a visit under way, or one dated today or earlier.
  def visit_done_by_default?(visit) = visit.status == "in_progress" || visit.scheduled_on <= business.today

  # JOB-04 (#496): the crew has finished: nothing left to happen and some of it was done. An open
  # job then waits for the office's Complete.
  def all_visits_done? = !visits.open.exists? && visits.where(status: "completed").exists?

  # Visits it still has to happen: scheduled or under way.
  def open_visit_count = visits.open.count

  # JOB-02: the status its visits give an open job. Visits call it under the job's row lock, with
  # their change. Only the status is written: a visit change mustn't fail on (or re-save) the
  # job's other fields, or count as an edit to the job form open in another tab.
  def refresh_status!
    return unless open?

    new_status = visit_status
    update_columns(status: new_status, updated_at: Time.current) if new_status != status
  end

  # Back to the status its visits give it, undoing Complete or Cancel. JOB-09: a cancelled job
  # takes back what it held, refused while that's in another job. A
  # completed job reopens only while no invoice that isn't void bills it, and its lines go back
  # to what they booked.
  def reopen!
    under_quote_lock do
      raise NotOpen, "#{number} is already open." if open?
      raise NotOpen, series.reopen_refusal(self) if series && series.reopen_refusal(self) # JOB-10

      QuoteWork.reclaim!(self, quote_lines) if status == "cancelled" && quote_id
      if status == "completed"
        billing = invoices.where.not(status: "void").order(:id).pluck(:number)
        raise NotOpen, "#{number} can't be reopened while #{billing.to_sentence} bills it. Void #{billing.one? ? "it" : "them"} first." if billing.any?

        TimeTracking.reopened!(self) # JOB-11: extra hours made at completion go
        QuoteWork.restore_booked!(self, quote_lines)
        line_items.reset
      end
      update!(status: visit_status, completed_at: nil, completed_by: nil, cancelled_at: nil, cancelled_by: nil, cancel_reason: nil)
      QuoteWork.refresh!(quote_id) if quote_id # QTE-09: a closed quote goes back to Approved
    end
  end

  # What the visits say: one under way, or work done with more to come, is In progress; visits
  # booked and none done yet is Scheduled; nothing booked is Unscheduled (needs scheduling).
  # Work done with nothing more booked stays In progress until staff complete the job.
  def visit_status
    statuses = visits.distinct.pluck(:status)
    if statuses.include?("in_progress") || statuses.include?("completed") then "in_progress"
    elsif statuses.include?("scheduled") then "scheduled"
    else "unscheduled"
    end
  end

  # The rows in the form, in the order they were sent.
  def line_items_attributes=(rows)
    @lines_assigned = true
    forget_values
    rows = rows.respond_to?(:values) ? rows.values : Array(rows)
    rows = rows.map(&:to_h)
    kept, removed = rows.partition { !ActiveModel::Type::Boolean.new.cast(_1["_destroy"]) }
    kept = kept.first(MAX_LINES + 1) # one over, so the limit is reported rather than silently applied
    super(kept.each_with_index.map { |row, index| row.merge("position" => index) } + removed)
  end

  # JOB-09: someone's work from a visit (My day), or the office correcting it: `totals` is what
  # `user` did on each line on that visit ({ job line id => quantity }). Each change is a new
  # entry for the difference, so the log keeps its history and two people logging at once never
  # overwrite each other. Takes the job's lock and needs the job open: done means done.
  def log_work!(user:, by:, totals:, visit: nil)
    with_lock do
      raise NotOpen, "#{number} is #{status_label.downcase}, so its work can't change." unless open?

      lines = line_items.index_by(&:id)
      # Typed entries only: JOB-11's tracked time is its own (source "time").
      had = WorkEntry.where(job_id: id, user_id: user.id, visit_id: visit&.id, source: "logged").group(:job_line_item_id).sum(:quantity)
      totals.to_h.transform_keys(&:to_i).filter_map do |line_id, total|
        next unless (line = lines[line_id])

        total = QuoteWork.check_quantity!(line.name, total) # #587: never a 500 at the column's limit
        raise QuoteWork::Refused, "#{line.name}: what was done can't be less than zero." if total.negative?

        change = total - had.fetch(line_id, 0).to_d
        next if change.zero?
        # JOB-11: an hourly line with tracked time takes its hours from the time, never typed too.
        raise QuoteWork::Refused, "#{line.name} takes its hours from tracked time. Change the time instead." if TimeTracking.time_driven?(line)

        WorkEntry.create!(job: self, job_line_item: line, visit:, user:, recorded_by: by, quantity: change)
      end
    end.tap { offer_work_done_later!(by:) } # QTE-10: more done than the quote has
  end

  # JOB-09: something done on site that the job didn't have: a catalog service at its price at the
  # job's location, or a custom line with no price, which the office prices before invoicing. It's
  # the job's own (no quote line), logged as `user`'s work.
  def add_site_line!(user:, by:, quantity:, visit: nil, catalog_item: nil, name: nil)
    quantity = quantity.to_s.strip.presence&.to_d
    raise QuoteWork::Refused, "Say how many were done." unless quantity&.positive?
    raise QuoteWork::Refused, "Choose a service or type what was done." unless catalog_item || name.to_s.strip.present?

    # The quote's lock first (JOB-09's order): its save changes the job's money (#507), which locks
    # the quote and refreshes the sibling jobs; taking the job first could deadlock with marking work
    # not going ahead or completing a sibling (quote, then jobs).
    under_quote_lock do
      raise NotOpen, "#{number} is #{status_label.downcase}, so its work can't change." unless open?

      attributes = { position: line_items.maximum(:position).to_i + 1, quantity: }
      attributes.merge!(catalog_item ? catalog_item.line_attributes.except("catalog_item_uid").merge("catalog_item_id" => catalog_item.id, "unit_price_cents" => site_price(catalog_item))
                                     : { name: name.to_s.squish.first(200), unit_price_cents: 0, price_pending: true })
      line = line_items.create!(attributes.merge(added_on_site_by: by))
      WorkEntry.create!(job: self, job_line_item: line, visit:, user:, recorded_by: by, quantity:)
      line_items.reset
      save!
      offer_work_done_later!(by:) unless line.price_pending # QTE-10: priced work the quote doesn't have
      notify_priced_site_line(line, by:) if line.unit_price_cents.positive?
      line
    end
  end

  # A service's price here; #642: one the quote has "Billed as used" at no more than the quote's.
  def site_price(catalog_item)
    cents = catalog_item.price_at(location)&.cents || 0
    as_used = quote&.line_items&.find { _1.billed_as_used && _1.catalog_item_id == catalog_item.id } unless quote&.recurring?
    as_used ? [ cents, as_used.unit_price_cents ].min : cents
  end

  # #582 (owner, 2026-12-02): a technician may add a catalog service at its price from a visit,
  # but the office hears about it, since it changes what's billed: a notice on the job
  # (site_priced_lines) and a team notification.
  def site_priced_lines = line_items.select { _1.added_on_site_by_id && _1.catalog_item_id && _1.unit_price_cents.positive? }

  def notify_priced_site_line(line, by:)
    NotificationType.deliver("site_line_priced", business:, subject: self, actor: by,
                             title: "#{by&.full_name || "A teammate"} added #{line.name} to #{number} on site",
                             body: "#{line.quantity.to_d.to_s("F").delete_suffix(".0")} × #{Money.new(line.unit_price_cents, currency).format} at its price in Services & prices",
                             path: Rails.application.routes.url_helpers.admin_job_path(self))
  end

  # Each unpriced line added on site needs a price typed for it (owner, 2026-11-23).
  def price_site_lines!(prices)
    unpriced = line_items.select(&:price_pending)
    missing = unpriced.reject { prices[_1.id].to_s.strip.match?(/\A\d+(\.\d{1,2})?\z/) }
    raise QuoteWork::Refused, "Price #{missing.map(&:name).to_sentence} before completing (type 0 for no charge)." if missing.any?

    unpriced.each do |line|
      line.update!(unit_price: prices[line.id].to_s.strip, price_pending: false)
    rescue ActiveRecord::RecordInvalid # #587: past what a line holds, said plainly
      raise QuoteWork::Refused, "#{line.name}: #{line.errors.map(&:full_message).to_sentence.sub(/\A./, &:downcase)}."
    end
    line_items.reset
  end

  # Who did what on each line: { job line id => [[user, quantity], ...] }, people with nothing
  # left after corrections dropped ("Marcus 4, Riley 2").
  def work_by_person
    timed = TimeTracking.time_driven_ids(line_items).to_a # JOB-11: their tracked time only
    sums = WorkEntry.where(job_id: id).where.not(job_line_item_id: nil).where.not(job_line_item_id: timed, source: "logged").group(:job_line_item_id, :user_id).sum(:quantity)
    users = User.where(id: sums.keys.map(&:last).uniq).index_by(&:id)
    by_line = sums.reject { _2.zero? }.each_with_object(Hash.new { |hash, key| hash[key] = [] }) { |((line_id, user_id), quantity), lines| lines[line_id] << [ users[user_id], quantity ] }
    by_line.each_value { |people| people.sort_by! { |user, quantity| [ -quantity, user&.first_name.to_s, user&.id.to_i ] } } # a grouped query has no order
  end

  # JOB-09: what's been logged on each line, else what it booked: where completion starts.
  def done_so_far
    logged = WorkEntry.where(job_id: id).group(:job_line_item_id).sum(:quantity)
    line_items.to_h { [ _1.id, logged.fetch(_1.id, _1.quantity) ] }
  end

  # QTE-10: what completion or logging did with work beyond the quote: the overrun change order it
  # drafted, or why it couldn't (another change order waits). Read by the page after the action.
  attr_reader :work_done_order, :work_done_refusal

  # QTE-10: drafts (or brings up to date) the change order offering this job's overrun work to the
  # client. Never fails the work it follows: a change order already waiting is said, not raised.
  def offer_work_done!(by:, extras: {})
    return if quote.nil? || quote.recurring? # JOB-10's occurrences don't claim the quote's lines

    @work_done_order = QuoteChangeOrder.draft_work_done!(self, by:, extras:)
  rescue QuoteChangeOrder::Refused => e
    @work_done_refusal = e.message
    nil
  end

  # After logging (a visit's work, or a line added on site), once committed, in its own locks.
  def offer_work_done_later!(by:)
    return unless quote_id && !quote.recurring?

    ActiveRecord.after_all_transactions_commit do
      Tenancy.with_business(business) { Job.find(id).offer_work_done!(by:) }
    rescue StandardError => e
      Rails.error.report(e, context: { job_id: id })
    end
  end

  # #507 (owner, 2026-12-01): a quote's job is valued as its invoices will bill it, its share of
  # the quote's discounts taken (QuoteValue), so its live jobs and the work not in a job add up to
  # the quote's total. Recurring quotes don't share (JOB-10). Read once per instance (the job page
  # asks for it several times); forgotten when its lines are assigned, on reload and on save.
  def totals
    return @totals if @totals

    @totals = (value = quote_value) ? value.totals_for(self) : super
  end

  # The cached totals as saved (by refresh_values!), without a reload.
  def take_cached_totals!
    columns = %w[subtotal_cents discount_total_cents tax_cents total_cents]
    assign_attributes(columns.zip(Job.where(id:).pick(*columns)).to_h)
    clear_attribute_changes(columns)
    forget_values
    self
  end

  def quote_value = defined?(@quote_value) ? @quote_value : (@quote_value = QuoteValue.for(self))

  def reload(*)
    forget_values
    super
  end

  # #507's backfill: every business's quote jobs, a business at a time. Returns how many quotes.
  def self.refresh_all_values!
    Business.find_each.sum do |business|
      Tenancy.with_business(business) do
        transaction do # a business at a time: no long lock on every job
          Quote.where(id: Job.where.not(quote_id: nil).select(:quote_id)).find_each.count { |quote| refresh_values!(quote) || true }
        end
      end
    end
  end

  # #507: the cached totals (lists, Home, the client page, the export) of a quote's jobs, worked out
  # together, as one job's quantities can move a sibling's share of a discount by a cent.
  # Idempotent: also the backfill (bin/rails jobs:refresh_values).
  def self.refresh_values!(quote)
    return if quote.nil? || quote.recurring?

    jobs = quote.jobs.includes(:line_items).to_a
    values_of(quote, jobs).each do |job, totals|
      cached = job.cached_totals(totals)
      job.update_columns(cached) if cached.any? { |column, cents| job[column] != cents }
    end
  end

  # { job => its totals } for these jobs of one quote, the live ones worked out together.
  def self.values_of(quote, jobs)
    live = QuoteValue.new(quote) if jobs.any? { _1.status != "cancelled" }
    jobs.to_h { |job| [ job, job.status == "cancelled" ? QuoteValue.new(quote, jobs: [ job ], rest: false).totals_for(job) : live.totals_for(job) ] }
  end

  # The data export's Taxes column: each quote's jobs worked out once per batch, not job by job.
  attr_writer :export_totals

  def export_totals = @export_totals || totals

  def self.preload_export_totals(jobs)
    jobs.select { _1.quote && !_1.quote.recurring? }.group_by(&:quote).each do |quote, same|
      values_of(quote, same).each { |job, totals| job.export_totals = totals }
    end
  end

  # #505 (owner, 2026-12-01): how much more the job's items come to than its approved quote has for
  # the same work, before tax and the quote's discount. Change orders (QTE-10, #368) will ask the
  # client. 0 without an approved quote.
  # #642 (D2): lines the quote doesn't have aren't billed until the client approves them, and a
  # "Billed as used" service the quote shows is approved with it, so neither is above the quote: the
  # job page says where each stands (admin/jobs/_site_priced_lines). What's left is a price raised.
  def above_quote_cents(value = quote_value)
    return 0 unless quote&.approved? && value

    lines = current_line_items
    as_used = QuoteChangeOrder.as_used_job_line_ids(lines.filter_map(&:id)) # held lines aren't in the Value (QuoteValue#held?)
    [ value.above_quote_cents(self) - lines.select { as_used.include?(_1.id) }.sum { BillingLedger.subtotal_cents(_1, currency) }, 0 ].max
  end

  def above_quote(value = quote_value) = Money.new(above_quote_cents(value), currency)

  # JOB-09: the quote's lines, locked in order (the quote and this job first), for claim changes.
  def quote_lines
    return {} unless quote_id

    @quote_lines ||= QuoteWork.lock!(quote_id, jobs: [ id ])
  end

  private

  # JOB-09's lock order: the quote, then this job (reloaded, as with_lock does), then its visits
  # and the quote's lines as the change needs them.
  def under_quote_lock(&)
    transaction do
      Quote.where(id: quote_id).lock.pluck(:id) if quote_id
      with_lock(&)
    end
  ensure
    @quote_lines = nil
  end

  # A job form changing lines from a quote takes the locks before the job's row is written.
  def lock_quote_work
    quote_lines if association(:line_items).loaded? && line_items.any?(&:changed_for_autosave?)
  end

  # CAT-07: a job moved to a location in another time zone keeps its open visits' clock times (9 am
  # stays 9 am, on the new location's clock), rather than the same moments (ClockTimes). Finished
  # visits keep the moment they happened.
  def keep_visit_clock_times
    from = Location.find_by(id: location_id_before_last_save)&.time_zone or return

    ClockTimes.keep(visits.open, from:, to: location.time_zone)
  end

  # PAY-06: invoiced work can't be changed without first cancelling the invoice (owner, 2026-11-23),
  # so a line billed on an invoice that isn't void stays: its final bill, or progress on it (PAY-08,
  # owner, 2026-12-01), a draft too, which would otherwise lose its link and escape the cap. Nor
  # can its price or quantity go below the progress it holds (#504). Completing for less than
  # booked isn't this: that shortfall is over-billing, credited next (PAY-08).
  def keeps_billed_lines
    removed = line_items.select(&:marked_for_destruction?).map(&:id).compact
    InvoiceLineItem.where(job_line_item_id: removed).where.not(invoice_status: "void").includes(:invoice, :job_line_item).group_by(&:job_line_item).each do |line, bills|
      where, fix = billed_on(bills)
      errors.add(:base, "#{line.name} #{where}. #{fix} first to remove it.")
    end
    keeps_progress_held
  end

  def keeps_progress_held
    changed = line_items.reject(&:marked_for_destruction?).select { _1.persisted? && _1.changed? }.index_by(&:id)
    return if changed.empty?

    progress = InvoiceLineItem.where(job_line_item_id: changed.keys, final: false).where.not(invoice_status: "void").includes(invoice: %i[line_items revisions])
    progress.group_by(&:job_line_item_id).each do |id, bills|
      line = changed[id]
      held = bills.sum { _1.invoice.charged_by_key.fetch(_1.key, 0) }
      next if BillingLedger.subtotal_cents(line, currency) >= held

      where, fix = billed_on(bills)
      errors.add(:base, "#{line.name} #{where} for #{Money.new(held, currency).format} of progress, more than it would now be worth. #{fix} first to lower it.")
    end
  end

  # Where a line is billed, and what to do first: void what went out, delete a draft.
  def billed_on(bills)
    sent, drafts = bills.map(&:invoice).uniq.partition(&:sent_at).map { |list| list.map(&:number).to_sentence.presence }
    if sent && drafts then [ "is billed on #{sent} and on draft #{drafts}", "Void the invoice and delete the draft" ]
    elsif sent then [ "is billed on #{sent}", "Void the invoice" ]
    else [ "is on draft #{drafts}", "Delete the draft" ]
    end
  end

  # An added row left empty is ignored rather than an error.
  def blank_new_line?(row)
    row["id"].blank? && %w[name description catalog_item_uid].all? { row[_1].blank? } && row["unit_price"].to_s.delete("^1-9").empty?
  end

  def assign_number_and_defaults
    return unless business

    self.number ||= business.next_document_number(:job)
    self.currency ||= business.currency_code
    self.tax_rates = TaxRate.for_new_document(client:, location:).map { { "name" => _1.name.to_s, "percent" => _1.percent.to_d.to_s("F") } } if tax_rates.blank? && quote.nil? && series.nil? # JOB-13: a series' job keeps the first job's tax
  end

  def location_source = quote

  # #622: the client approved this work, so its job is made even where no new work starts.
  def continues_work_at_location? = quote&.approved? == true || series_id.present? # JOB-13: a job's series, agreed with the client

  def forget_values = remove_instance_variable_if(:@totals, :@quote_value)

  def remove_instance_variable_if(*names) = names.each { remove_instance_variable(_1) if instance_variable_defined?(_1) }

  # #507: what changes a quote's job's money: its lines, tax, discount, status or cached totals.
  def money_changing?
    new_record? || line_items.any? { _1.new_record? || _1.marked_for_destruction? || _1.changed_for_autosave? } ||
      will_save_change_to_any?(*%w[status tax_rates prices_include_tax discount_kind discount_percent discount_amount_cents subtotal_cents discount_total_cents tax_cents total_cents])
  end

  def will_save_change_to_any?(*columns) = columns.any? { will_save_change_to_attribute?(_1) }

  def lock_quote_for_money
    Quote.where(id: quote_id).lock.pluck(:id)
    @money_changed = true
  end

  def cache_totals
    forget_values
    super
  end
end
