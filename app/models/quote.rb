# A quote for a client (QTE-01). Drafts are built and autosaved in the builder; sending,
# the client page, approval and revisions come with QTE-02..QTE-06.
#
# Everything a client will see is copied onto the quote when it's made (line items from the
# catalog, tax rates, terms, currency), so later catalog, tax or settings changes never
# alter it. Totals always come from Pricing::DocumentTotals (PLT-08); the *_cents total
# columns are a cache for lists, refreshed on every save.
class Quote < ApplicationRecord
  include BusinessOwned
  include AtLocation # CAT-07
  include LocationRepricing # CAT-08
  include PricedDocument
  include PoReference # #656
  include BuiltDocument
  include DocumentAttachments
  include HasPdf
  include SentDetails # #581
  include RevisionNotice # #582
  include EmailedDocument # QTE-04, PAY-02: delivery warnings
  include ScamWordingCheck
  checks_wording :message, :terms, where: -> { "quote #{number}" } # #673

  # QTE-04 sends (draft → sent); QTE-05 records the client's answer. "Viewed" comes from the
  # client link and "expired" from expires_on, so neither is stored.
  STATUSES = %w[draft sent approved declined changes_requested].freeze
  UNANSWERED_STATUSES = %w[draft sent changes_requested].freeze # #625: still open work, so its files are kept

  belongs_to_business_record :client
  belongs_to_business_record :property, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :ready_for_review_by, class_name: "User", optional: true # QTE-07
  belongs_to_business_record :service_request, optional: true # CLI-04: the request it came from
  belongs_to :rest_of_quote, class_name: "Quote", optional: true # QTE-10: "Quote the rest" (set by quote_the_rest!)
  after_destroy { service_request&.quote_removed! }
  belongs_to :sent_by, class_name: "User", optional: true
  has_many :sends, -> { recent }, class_name: "QuoteSend", inverse_of: :quote, dependent: :delete_all
  has_many :email_messages, as: :related, dependent: :nullify
  # The quote's own answers; a change order's are its own (QTE-10, QuoteChangeOrder#response).
  has_many :responses, -> { where(change_order_id: nil).order(:created_at, :id) }, class_name: "QuoteResponse", inverse_of: :quote, dependent: :delete_all
  has_one :approval, -> { where(kind: "approved", change_order_id: nil) }, class_name: "QuoteResponse", inverse_of: :quote
  # QTE-10: changes to the approved quote during the work, oldest first.
  has_many :change_orders, -> { order(:number) }, class_name: "QuoteChangeOrder", inverse_of: :quote, dependent: :destroy
  has_many :events, -> { order(:occurred_at, :id) }, class_name: "QuoteEvent", inverse_of: :quote, dependent: :delete_all
  has_many :revisions, -> { order(:number) }, class_name: "QuoteRevision", inverse_of: :quote, dependent: :delete_all
  # JOB-09: the work it became, in one or more jobs, each taking whole lines or part of a line's
  # quantity.
  has_many :jobs, -> { order(:id) }, inverse_of: :quote, dependent: :nullify
  has_many :invoices, dependent: :restrict_with_exception # PAY-01: what it was billed as

  # JOB-10: a quote that repeats has a series (set up in the builder): approved once, it makes a job
  # per occurrence, each billed from its own job (PAY-06), never from the quote.
  has_one :series, class_name: "JobSeries", inverse_of: :quote, dependent: :destroy, autosave: true
  def recurring? = series.present? && !series.marked_for_destruction?

  # JOB-10: what stops a recurring draft going out (no first date, say); nil when nothing does.
  def schedule_problem = (series.problem if draft? && recurring?)

  # JOB-10: a repeating quote whose first visit's date has passed can't be approved as is: its first
  # visits would be missed. The client asks for an updated quote (a revision with new dates).
  def schedule_passed? = recurring? && series.starts_on.present? && series.starts_on < series.today
  def schedule_passed_message = "The first visit date has passed. Ask #{business.name} for an updated quote."

  # JOB-10: what the client is still expected to pay for a repeating quote's visits, with tax (the
  # figure its page shows; PAY-07 caps deposits with it). nil for other quotes.
  def series_still_expected_cents = (SeriesProgress.new(series).totals.still_expected if recurring?)

  class SchedulePassed < StandardError; end
  has_many :line_items, -> { order(:position, :id) }, class_name: "QuoteLineItem", inverse_of: :quote,
           dependent: :delete_all, autosave: true

  normalizes :title, with: ->(value) { value.to_s.squish.presence }
  normalizes :message, :internal_notes, :terms, with: ->(value) { value.to_s.strip.presence }

  validates :number, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :title, length: { maximum: 120 }
  validates :message, :terms, length: { maximum: 5_000 }
  validates :internal_notes, length: { maximum: 5_000 }
  validate :property_belongs_to_client

  before_validation :assign_number_and_defaults, on: :create
  before_validation :note_catalog_prices # QTE-08

  scope :drafts, -> { where(status: "draft") }
  # JOB-09: approved, with a line some of whose quantity no job holds yet ("Work not booked").
  # QTE-09: work marked not going ahead isn't to do.
  scope :with_work_to_do, -> { where(status: "approved").where(<<~SQL.squish) }
    EXISTS (SELECT 1 FROM quote_line_items WHERE quote_line_items.quote_id = quotes.id
            AND quote_line_items.claimed_quantity + quote_line_items.not_going_ahead_quantity < quote_line_items.quantity)
    AND NOT EXISTS (SELECT 1 FROM job_series WHERE job_series.quote_id = quotes.id)
  SQL
  scope :unarchived, -> { where(archived_at: nil) }
  scope :archived, -> { where.not(archived_at: nil) }

  # QTE-06: the list's tabs. "Expired" and "awaiting response" depend on the business's today.
  # QTE-09: Approved holds quotes whose work isn't all finished, "Partly done" those of them with
  # some work done or dropped, and Closed the finished ones.
  FILTERS = { "all" => "All", "awaiting" => "Awaiting response", "changes_requested" => "Changes requested", "draft" => "Drafts",
              "approved" => "Approved", "partly_done" => "Partly done", "closed" => "Closed", "declined" => "Declined", "expired" => "Expired",
              "archived" => "Archived" }.freeze
  # QTE-09: approved and open, with a line finished (done or not going ahead) or a completed job.
  scope :partly_done, -> { where(status: "approved", closed_at: nil).where(<<~SQL.squish) }
    quotes.lines_finished_count > 0 OR EXISTS (SELECT 1 FROM jobs WHERE jobs.quote_id = quotes.id AND jobs.status = 'completed')
  SQL

  def self.filtered(filter, today:)
    case filter
    when "all" then unarchived
    when "archived" then archived
    when "awaiting" then unarchived.where(status: "sent").where("quotes.expires_on IS NULL OR quotes.expires_on >= ?", today)
    when "expired" then unarchived.where(status: "sent").where("quotes.expires_on < ?", today)
    when "approved" then unarchived.where(status: "approved", closed_at: nil)
    when "partly_done" then unarchived.partly_done
    when "closed" then unarchived.where(status: "approved").where.not(closed_at: nil)
    else unarchived.where(status: filter)
    end
  end

  # How many quotes each tab holds, in one query (and one for "Partly done", which is within Approved).
  def self.filter_counts(today:)
    bucket = sanitize_sql_array([ <<~SQL.squish, today ])
      CASE WHEN quotes.archived_at IS NOT NULL THEN 'archived'
           WHEN quotes.status = 'sent' AND quotes.expires_on < ? THEN 'expired'
           WHEN quotes.status = 'sent' THEN 'awaiting'
           WHEN quotes.status = 'approved' AND quotes.closed_at IS NOT NULL THEN 'closed'
           ELSE quotes.status END
    SQL
    counts = group(Arel.sql(bucket)).count
    FILTERS.keys.index_with { counts.fetch(_1, 0) }
           .merge("all" => counts.except("archived").values.sum, "partly_done" => unarchived.partly_done.unscope(:order).count)
  end

  # By quote number, or by client (name, phone, email or address, as CLI-02 searches).
  def self.search(query)
    query = query.to_s.strip
    return all if query.empty?

    where("quotes.number ILIKE ?", "%#{sanitize_sql_like(query)}%").or(where(client_id: Client.search(query).select(:id)))
  end

  def draft? = status == "draft"
  def sent? = status == "sent"
  # QA #274: an expired quote can't be answered as is; it's renewed with a revision (QTE-06),
  # whose own send is what counts, so an undelivered email isn't warned about meanwhile.
  def awaiting_client? = sent? && !expired?
  def approved? = status == "approved"

  # QTE-09: an approved quote whose every line is done or not going ahead. It stays approved
  # underneath (billing, deposit take-backs and the approved PDF carry on); a reopened job, an
  # undone "Not going ahead" or a voided direct bill takes it back to Approved.
  def closed? = approved? && closed_at.present?

  # QTE-09: the progress the client's page shows: approved quotes only, and not recurring ones
  # (JOB-10's series view replaces it).
  def shows_progress? = approved? && !recurring?
  # ledger: a BillingLedger the page already read for this quote, shared rather than read twice.
  def progress(ledger: nil) = @progress ||= QuoteProgress.new(self, ledger:)

  def reload(...)
    @progress = nil
    @shortfall_rows = nil
    super
  end

  # QTE-09: "Closed" once every line is done or not going ahead (staff and the client's page).
  def display_status = closed? ? "closed" : (expired? ? "expired" : status)

  # QTE-09: keeps "2 of 3 done" and Closed in step with the quote's work. Callers hold the quote's
  # lock (JOB-09's order). Records the quote closing on the client's timeline (CLI-05).
  def refresh_progress!(by: nil)
    return unless approved?

    Job.refresh_values!(self) # #507: work dropped or back, or a job's work changing, moves its jobs' shares
    reload
    # JOB-10: a recurring quote closes when its series ends; its lines are never claimed or finished.
    finished = recurring? ? 0 : progress.finished_count
    closing = recurring? ? series.ended? : progress.all_finished?
    changes = { lines_finished_count: finished, closed_at: (closing ? closed_at || Time.current : nil) }
    return if changes.all? { |key, value| self[key] == value }

    was_closed = closed_at.present?
    update_columns(changes)
    ClientEvent.record!(client, :quote_closed, subject: self, by:) if closing && !was_closed
  ensure
    @progress = nil
  end

  class WorkRefused < StandardError; end

  # QTE-09: marks `quantity` of a line's to-do work (all of it by default) "Not going ahead", with a
  # note the client sees. No email: staff tell the client, and the page shows the note (owner,
  # 2026-11-22). Takes the quote's lock, then its jobs by id, then its lines (JOB-09's order).
  def drop_work!(line_key, quantity: nil, note: nil, by:)
    transaction do
      lines = QuoteWork.lock!(id, jobs: jobs.ids)
      reload
      raise WorkRefused, "Only an approved quote's work can be marked not going ahead." unless approved?
      raise WorkRefused, "A recurring quote's occurrences are skipped instead." if recurring?

      line = lines.values.find { _1.key == line_key.to_s } or raise ActiveRecord::RecordNotFound
      quantity = quantity.to_s.strip.presence ? parse_quantity(quantity) : line.to_do_quantity
      QuoteWork.drop!(line, quantity, note:, replace_note: true)
      ClientEvent.record!(client, :work_not_going_ahead, subject: self, by:,
                          items: [ work_item(line, quantity) ], note: line.not_going_ahead_note) # CLI-05
      refresh_progress!(by:)
      line
    end
  rescue QuoteWork::Refused => e
    raise WorkRefused, e.message
  end

  # QTE-09: undoes it: the line's work marked not going ahead is to do again (never in a job, so
  # always free). Same locks.
  def restore_work!(line_key, by:)
    transaction do
      lines = QuoteWork.lock!(id, jobs: jobs.ids)
      reload
      raise WorkRefused, "Only an approved quote's work can be changed." unless approved?

      line = lines.values.find { _1.key == line_key.to_s } or raise ActiveRecord::RecordNotFound
      quantity = QuoteWork.restore!(line)
      ClientEvent.record!(client, :work_back_to_do, subject: self, by:, items: [ work_item(line, quantity) ]) # CLI-05
      refresh_progress!(by:)
      line
    end
  rescue QuoteWork::Refused => e
    raise WorkRefused, e.message
  end

  # "Tree removal (4 of 10)" for the timeline: what a change was about, kept with the event.
  def self.work_item(line, quantity)
    quantity = quantity.to_d
    whole = quantity == line.quantity.to_d
    { "name" => line.name.presence || "Item", "quantity" => QuoteWork.number(quantity), **(whole ? {} : { "of" => QuoteWork.number(line.quantity) }) }
  end
  delegate :work_item, to: :class
  # Only drafts change. A sent quote is revised (QTE-06); an approved one changes only through a
  # change order (QTE-10).
  def editable? = draft?

  # QTE-10: Change quote: an approved quote whose work isn't finished (closed), not recurring (JOB-10
  # uses a new quote), not archived, and whose client wasn't erased.
  def changeable? = approved? && !closed? && !recurring? && !archived? && !client.erased?

  # QTE-10: the change order waiting (a draft, or sent and still valid), if any. One sent and past its
  # date isn't waiting; it's marked expired when the next change starts (never on a page view).
  def waiting_change_order = change_orders.reverse.find { _1.waiting? && !_1.expired? }

  # QTE-10: "Change order sent" on the list while one waits for the client.
  def change_order_sent? = change_orders.any? { _1.status == "sent" && !_1.expired? }

  # QTE-10: "Quote the rest": a new draft for the client with what completed jobs did short, at the
  # lines' prices, linked to this quote. QTE-07's members open it as their own draft.
  def shortfall_rows
    @shortfall_rows ||= shortfall_rows!
  end

  def shortfall_rows!
    lines = line_items.to_a
    claims = JobClaim.where(quote_line_item_id: lines.map(&:id)).where.not(job_id: nil).includes(:job, :job_line_item).to_a
    lines.filter_map do |line|
      short = claims.select { _1.quote_line_item_id == line.id && _1.job.status == "completed" && _1.job_line_item }
                    .sum { [ _1.quantity.to_d - _1.job_line_item.quantity.to_d, 0 ].max }
      [ line, short ] if short.positive?
    end
  end

  def quote_the_rest!(by:)
    rows = shortfall_rows!
    raise WorkRefused, "Nothing on #{number} was done short." if rows.empty?

    transaction do
      lock!
      # Pressed again (or by someone else): the draft already started for it, not another.
      existing = Quote.where(rest_of_quote_id: id, status: "draft").order(:id).first
      next existing if existing
      copy = Quote.start(client:, property:, created_by: by, location: (location if location.taking_work?))
      copy.assign_attributes(title: "Rest of #{title.presence || number}".truncate(120), terms:, prices_include_tax:, rest_of_quote_id: id, po_reference:)
      copy.tax_rate_list = tax_rate_list
      copy.priced_for_location = pricing_location
      copy.sync_line_items(BuiltDocument.rows_from(rows.map(&:first)).zip(rows).map { |row, (line, short)| row.merge("quantity" => QuoteWork.number(short), "discount_kind" => (line.discount_kind if line.discount_kind == "percent")) })
      copy.save!
      QuoteEvent.record!(copy, :duplicated, by:, from: number)
      copy
    end
  end

  # QTE-06: a sent quote reopened as a draft of its next revision. The client sees that it's
  # being updated (not the unfinished edits) until it's sent again.
  def revising? = draft? && revision > 1

  # Any quote the client has been sent and hasn't approved: sent (expired or not), changes
  # requested, or declined. Not archived ones (restore first).
  def revisable? = status.in?(%w[sent changes_requested declined]) && !archived?

  # Keeps what the client was sent as revision N and reopens the quote as the draft of revision
  # N+1. The record is the snapshot (with its files, which are then kept even if removed from
  # the draft) plus the stored PDF if there is one: the same content as sent, though its status
  # line may say how the client answered. Nothing is rendered here. An expired quote gets the
  # business's usual validity from today, and an "update requested" is answered by the next send.
  def revise!(by:)
    transaction do
      lock!
      raise ArgumentError, "Quote #{number} can't be revised." unless revisable?

      snapshot = QuoteResponse.snapshot_of(self).merge(
        "files" => attachments_attachments.includes(:blob).map { { "blob_id" => _1.blob_id, "filename" => _1.filename.to_s } }
      )
      revisions.create!(business:, number: revision, snapshot:, status: expired? ? "expired" : status, pdf_blob_id:, sent_at:, revised_by: by)
      days = business.quote_expiry_days.to_i
      self.expires_on = business.today + days.days if past_expiry? && days.positive?
      assign_attributes(status: "draft", revision: revision + 1, update_requested_at: nil, pdf_blob_id: nil, pdf_digest: nil)
      save!(validate: false)
      QuoteEvent.record!(self, :revised, by:, revision:)
    end
  end

  # QTE-05: the client can approve, decline or ask for changes while the quote is sent and
  # still valid. A superseded revision can't be answered: its page now shows the latest, and
  # an answer posted from an old page fails the version check (Changed).
  def open_for_response? = sent? && !expired?

  def archived? = archived_at.present?

  # QTE-06: staff tidy the list. Archiving hides a quote from the list's other tabs; the client's
  # link keeps working.
  # Drafts aren't archived (delete them instead): only quotes that went out.
  def archivable? = !draft? && !archived?

  def archive!(by:)
    raise ArgumentError, "Delete a draft instead of archiving it." if draft?

    transaction { update_columns(archived_at: Time.current) && QuoteEvent.record!(self, :archived, by:) } unless archived?
  end

  def unarchive!(by:)
    transaction { update_columns(archived_at: nil) && QuoteEvent.record!(self, :unarchived, by:) } if archived?
  end

  # A sent quote that hasn't been answered (or the client asked for changes) can be given a new
  # valid-until date, including one that has already expired: any day from tomorrow to a year
  # out. The client's links are kept alive past it (PLT-12 grace), so "the same link" holds.
  def expiry_extendable? = status.in?(%w[sent changes_requested])
  MAX_VALIDITY = 1.year

  def extend_expiry!(date, by:)
    date = Date.parse(date.to_s) rescue nil # rubocop:disable Style/RescueModifier
    raise ArgumentError, "Choose a date after today." unless date && date > business.today
    raise ArgumentError, "Choose a date within a year." if date > business.today + MAX_VALIDITY

    transaction do
      lock!
      raise ArgumentError, "Only a sent quote's expiry can be extended." unless expiry_extendable?

      from = expires_on
      self.expires_on = date
      save!(validate: false)
      ClientLink.active.where(linkable: self).where("expires_at IS NOT NULL AND expires_at < ?", client_link_expires_at)
                .update_all(expires_at: client_link_expires_at)
      QuoteEvent.record!(self, :expiry_extended, by:, from: from&.iso8601, to: date.iso8601)
    end
  end

  # A new draft from this one: the lines, title, terms and discount. Numbers, dates, sends and
  # taxes start fresh (today's rates for the client). For the same client it keeps the
  # property, message, internal notes and files; for another client it keeps none of those,
  # since they're about the first client (their yard's photos, a gate code, "Hi Maria").
  def duplicate!(client: self.client, by: nil)
    same_client = client.id == client_id
    transaction do
      copy = Quote.start(client:, property: (property if same_client), created_by: by, location: (location if location.taking_work?))
      copy.assign_attributes(title:, terms:, prices_include_tax:, discount_kind:, discount_percent:, discount_amount_cents:)
      copy.priced_for_location = pricing_location # CAT-08: copied prices; a different location offers its own
      copy.assign_attributes(message:, internal_notes:) if same_client
      copy.sync_line_items(BuiltDocument.rows_from(current_line_items))
      series&.copy_for(copy) # JOB-10: it repeats the same way
      attachments.each { copy.attachments.attach(_1.blob) } if same_client
      copy.save!
      QuoteEvent.record!(copy, :duplicated, by:, from: number)
      copy
    end
  end

  # Staff can also record an approval after the client asked for changes or declined (they
  # agreed on the phone after all; #495, owner 2026-12-01), but not on an expired quote: its
  # dates come first.
  def staff_can_approve? = status.in?(%w[sent changes_requested declined]) && !past_expiry? && !schedule_passed?

  # Why a response was refused; the message is for the client page.
  class NotOpen < StandardError; end
  class Changed < StandardError; end

  # Records the client's answer (through `link`) or an approval staff record for the client
  # (`by`), and moves the quote to the matching status, once: the quote row is locked and must
  # still be open, so a double tap, a second device or a racing staff member records nothing
  # more. `version` is the lock_version the client's page showed; approving a quote that has
  # changed since is refused. Raises ActiveRecord::RecordInvalid for a missing name or note.
  RESPONSE_STATUS = { approve: "approved", decline: "declined", request_changes: "changes_requested" }.freeze
  def record_response!(action, link: nil, by: nil, version: nil, **attributes)
    kind = RESPONSE_STATUS.fetch(action.to_sym)
    transaction do
      lock!
      staff_approval = by && kind == "approved" && staff_can_approve?
      raise NotOpen, "This quote isn't open for a response." unless (open_for_response? || staff_approval) && !client.erased?
      raise Changed, "This quote was updated after you opened it." if version && version.to_i != lock_version
      raise SchedulePassed, schedule_passed_message if kind == "approved" && schedule_passed? # JOB-10

      response = responses.create!(business:, kind:, client_link: link, recorded_by: by, quote_version: lock_version, revision:, **attributes)
      # Only the status changes; the quote's content was frozen when it was sent, so its
      # validations aren't re-run (a rule added since mustn't block the client's answer).
      self.status = kind
      # #495: an archived quote staff mark approved (a declined one, archived as the help suggests)
      # comes back to the lists, under Approved.
      if staff_approval && archived?
        self.archived_at = nil
        unarchived = true
      end
      save!(validate: false)
      QuoteEvent.record!(self, :unarchived, by:) if unarchived
      ClientEvent.record!(client, "quote_#{kind}", subject: self, by:, revision:, via: link && !by ? "client" : "staff") # CLI-05
      Funnel.reached!(business, :quote_approved, client:) if kind == "approved" # #614; #618: not a test client's
      response
    end.tap { (recurring? ? start_series_after_approval(by) : create_job_after_approval(by)) if kind == "approved" }
  end

  # QTE-04: what the client sees is frozen from here on (changes after sending are revisions,
  # QTE-06). Records the send, and on the first one marks the quote sent and records the
  # billable "quote_sent" usage event exactly once (BIL-02). Returns the QuoteSend.
  # MKT-04: whether the last mark_sent! was the business's first quote ever sent.
  def first_quote_sent? = @first_quote_sent == true

  # QTE-07: someone who drafts quotes for their assigned requests but doesn't send them hands
  # the draft to the office: it's recorded, and the people who manage quotes hear (NTF-02).
  # Marking it again changes nothing (no second notice); it needs a line to be worth checking.
  def mark_ready_for_review!(by:)
    marked = transaction do
      lock!
      raise ArgumentError, "Only a draft can be marked ready for review." unless draft?
      raise ArgumentError, "Add at least one line before marking it ready." if line_items.none?
      next false if ready_for_review_at

      update!(ready_for_review_at: Time.current, ready_for_review_by: by)
      QuoteEvent.record!(self, :ready_for_review, by:)
      true
    end
    return unless marked

    NotificationType.deliver("quote_ready_for_review", business:, subject: self, actor: by,
                             title: "#{by&.full_name || "A teammate"}'s quote #{number} for #{client.display_name} is ready to check",
                             body: "Check it, then send it.", path: Rails.application.routes.url_helpers.admin_quote_path(self))
  end

  # Waiting for the office: only the first revision (the office's own revisions aren't handed over).
  def ready_for_review? = draft? && revision == 1 && ready_for_review_at.present?

  # The person who marked it changed it again: it's theirs until they mark it ready again.
  def clear_ready_for_review! = update_columns(ready_for_review_at: nil, ready_for_review_by_id: nil)

  def mark_sent!(by:, channel:, recipient: nil, cc: nil, email_message: nil)
    transaction do
      lock!
      raise ArgumentError, "a #{status} quote can't be sent" unless draft? || sent? || copy_sendable?
      raise ArgumentError, "the client's details were erased" if client.erased? # INS-02
      raise ArgumentError, "choose the quote's property first" if needs_property? # #495
      raise ArgumentError, schedule_problem if schedule_problem # JOB-10

      copy = approved? # #289: a copy of what was approved: not usage, not a first quote, no automations
      # QTE-07: sent, so no longer waiting for review (the quote's history keeps who marked it).
      update!(status: "sent", sent_at: Time.current, sent_by: by, ready_for_review_at: nil, ready_for_review_by: nil) if draft?
      unless copy
        # ACC-05: when the business sent its first quote, for time-to-first-quote (no PII).
        # #618: a test quote to yourself isn't the first quote (the funnel counts real clients).
        @first_quote_sent = !client.test_client? && Business.where(id: business_id, first_quote_sent_at: nil).update_all(first_quote_sent_at: Time.current) == 1
        Funnel.test_sent!("quote") if client.test_client? && sends.none?
        UsageEvent.record!("quote_sent", self, client:, at: sent_at || Time.current) # #615: its client is served
      end
      ClientEvent.record!(client, :quote_sent, subject: self, by:, channel:, revision:, **(copy ? { copy: true } : {})) # CLI-05
      sends.create!(business:, user: by, channel:, recipient:, cc:, email_message:, revision:)
    end
  end

  # The link the client opens: the newest active one with at least a month left (so an emailed
  # link doesn't die soon after it's read), or a new one.
  # It lets the client answer the quote (QTE-05); older links without those actions are replaced.
  CLIENT_ACTIONS = %w[approve decline request_changes].freeze
  def client_link!
    link = ClientLink.active.where(linkable: self).where("actions @> ARRAY[?]::varchar[]", CLIENT_ACTIONS).order(created_at: :desc).first
    link && (link.expires_at.nil? || link.expires_at > 30.days.from_now) ? link : ClientLink.issue!(self, actions: CLIENT_ACTIONS)
  end

  # Whether it can go out: it needs something to quote, and a valid-until date that hasn't
  # passed (an expired quote is renewed with a revision, QTE-06).
  def sendable? = (draft? || sent?) && line_items.any? && !past_expiry? && !client.erased? && !needs_property? && schedule_problem.nil?

  JOB_NEEDS_PROPERTY = "No job was made yet: choose where the work happens."

  # #495: an approved quote's job can't be made without someone choosing where the work happens.
  def job_needs_property? = property_id.nil? && client.properties.many?

  # #495: approved, the automatic job is on, work is still to do and no job was made, because
  # the quote names no property among several (Job::NeedsProperty).
  def automatic_job_waiting_for_property?
    approved? && !recurring? && business.auto_create_jobs && job_needs_property? && jobs.none? && line_items.any? { _1.to_do_quantity.positive? }
  end

  # #495: a draft with no property whose client now has exactly one takes it.
  def fill_only_property!
    update!(property: client.properties.first) if draft? && property_id.nil? && client.properties.one?
  end

  # #495: a draft for a client with several properties goes out once one is chosen.
  def needs_property? = draft? && property_id.nil? && client.properties.many?

  # #289: an approved quote can go out again as a copy of what was approved (a lost email, a
  # second contact). It stays approved, its valid-until date no longer matters, and it never
  # counts toward the plan's quotes.
  def copy_sendable? = approved? && !archived? && line_items.any? && !client.erased?

  # BIL-02/03: whether sending it now counts toward the plan's quotes: its first send only
  # (resends and revisions of a quote that went out never count).
  def counts_toward_usage? = draft? && sends.none?
  def past_expiry? = expires_on.present? && expires_on < business.today

  # Clients only ever see quotes that were sent (QTE-03): a draft is never reachable.
  def client_visible? = !draft?
  # The client page itself also opens while a new revision is being prepared (QTE-06).
  def client_page_visible? = client_visible? || revising?

  # What the client page says about the quote.
  def client_state
    return :revising if revising?
    return status.to_sym if status.in?(%w[draft approved declined changes_requested])
    return :expired if expired?

    :awaiting
  end

  def expired? = past_expiry? && status == "sent"

  # #490: what the client asked to change on this revision, shown back to them while they wait.
  def change_request = (responses.reverse.find { _1.kind == "changes_requested" && _1.revision == revision } if status == "changes_requested")

  # QTE-02: the PDF. Sent quotes keep theirs (the same file until something on it changes);
  # drafts are rendered fresh for staff.
  def pdf_html = PdfDocument.render("pdfs/quote", quote: self, business:, details: details(live: !store_pdf?)) # #581: as sent
  def pdf_filename = "Quote #{number}.pdf"
  def pdf_paper = PdfRenderer.paper_for(business.country)
  def store_pdf? = !draft?
  # What a stored PDF must match: the template version (bump PDF_VERSION to replace stored files
  # after a template fix), the quote's own content (any saved edit bumps lock_version) and status,
  # and the client and property it names. Not the letterhead or the expiry date: a sent PDF
  # keeps the business's details as sent, and says "Valid until" either way.
  # 3: emoji and non-Latin scripts drawn instead of boxes (#489).
  PDF_VERSION = 3
  def pdf_fingerprint
    [ PDF_VERSION, id, lock_version, status, *pdf_details_fingerprint ].join(":")
  end

  # Make the PDF when a quote is sent or answered, ahead of the first download.
  after_commit -> { QuotePdfJob.perform_later(business_id, id) }, on: :update, if: -> { saved_change_to_status? && store_pdf? }

  def pdf_footer
    %(<div style="width:100%;margin:0 0.55in;display:flex;justify-content:space-between;font:7.5pt sans-serif;color:#64748b">) +
      %(<span>#{ERB::Util.h(details(live: !store_pdf?).business.name)}, quote #{ERB::Util.h(number)}</span>) +
      %(<span>Page <span class="pageNumber"></span> of <span class="totalPages"></span></span></div>)
  end

  # The status in words, for the document. From the status alone, so a sent quote's stored PDF
  # doesn't change when its date passes (the client page shows expiry separately).
  STATUS_LABELS = { "draft" => "Draft", "sent" => "Awaiting approval", "approved" => "Approved", "declined" => "Declined",
                    "changes_requested" => "Changes requested" }.freeze
  def state_label = STATUS_LABELS.fetch(status)
  def client_state_label
    return "Closed" if closed? # QTE-09; the PDF keeps state_label ("Approved")

    client_state == :expired ? "Expired" : state_label
  end

  # PLT-12: the partial client links render for a quote.
  def client_link_partial = "client/quotes/quote"

  # PLT-12: a quote's link outlives the quote by a month, so an expired quote can still be
  # seen and an update asked for; never less than the default link lifetime.
  CLIENT_LINK_GRACE = 30.days
  def client_link_expires_at
    default = ClientLink::DEFAULT_LIFETIME.from_now
    return [ series.link_expires_at, default ].max if approved? && recurring? # JOB-10: alive while it runs
    return default unless expires_on

    [ expires_on.in_time_zone(business.time_zone).end_of_day + CLIENT_LINK_GRACE, default ].max
  end

  # Starts a draft for a client with the business's defaults: next number, expiry, terms,
  # and the tax rates new documents get (none for a tax-exempt client).
  # QTE-07: the drafts someone who quotes their assigned requests may open: ones they made from a
  # request, never sent (a sent quote revised by the office is a draft again, but not theirs).
  # QTE-10: and drafts they made with "Quote the rest" for a job they're on.
  def self.own_drafts_for(user) = where(created_by_id: user.id, status: "draft", revision: 1).where.not(service_request_id: nil).or(where(created_by_id: user.id, status: "draft", revision: 1).where.not(rest_of_quote_id: nil))

  def self.start(client:, property: nil, created_by: nil, location: nil)
    # #495 (owner, 2026-12-01): with several properties, none is guessed; the owner picks one.
    create!(client:, property: property || (client.properties.first if client.properties.one?), created_by:, location:)
  end

  private

  def parse_quantity(value)
    value = value.to_s.strip
    raise WorkRefused, "Type how many, like 2 or 1.5." unless value.match?(/\A\d+(\.\d{1,4})?\z/)

    value.to_d
  end

  def assign_number_and_defaults
    return unless business

    self.number ||= business.next_document_number(:quote)
    self.currency ||= business.currency_code
    self.expires_on ||= business.today + business.quote_expiry_days.to_i.days if business.quote_expiry_days.to_i.positive?
    self.terms ||= business.quote_terms
    self.tax_rate_list = TaxRate.for_new_document(client:, location:) if tax_rates.blank?
  end

  # JOB-01: an approved quote becomes a job when the business has that on (the default). It
  # runs once the approval has committed (a client's approval runs inside the link's
  # transaction), so it can never undo the answer or hold its locks; if it fails, staff can
  # still make the job from the quote page. Expected refusals (an archived client) aren't errors.
  def create_job_after_approval(by)
    return unless business.auto_create_jobs

    ActiveRecord.after_all_transactions_commit do
      Tenancy.with_business(business) { Job.from_quote!(self, by:) }
    rescue ActiveRecord::RecordInvalid, Job::NotOpen, QuoteWork::Refused => e
      Rails.logger.info("No automatic job for quote #{id}: #{e.message}")
    rescue StandardError => e
      Rails.error.report(e, context: { quote_id: id })
    end
  end

  # JOB-10: no automatic job for a recurring quote (JOB-01): its series starts instead, once the
  # approval has committed, making the first jobs and sending "Your schedule". If it fails, the
  # nightly run starts it.
  def start_series_after_approval(by)
    ActiveRecord.after_all_transactions_commit do
      Tenancy.with_business(business) { series.start!(by:) }
    rescue StandardError => e
      Rails.error.report(e, context: { quote_id: id })
    end
  end

  # QTE-08: the catalog price at the quote's location of each line just added (or given another
  # service), so a later price list change is told apart from a price typed in.
  # #642 (owner, D2): a line of a "Billed as used" service takes the flag with it, and its quantity
  # isn't counted: the client approves its price each, and a job bills what it uses.
  def note_catalog_prices
    return unless association(:line_items).loaded? # no lines were added in memory

    due = line_items.select(&:catalog_price_due?)
    if due.any?
      items = CatalogItem.where(id: due.filter_map(&:catalog_item_id)).index_by(&:id)
      overrides = LocationPrice.cents_at(location, items.values)
      due.each do |line|
        line.catalog_price_cents = items[line.catalog_item_id]&.price_at(location, overrides:)&.cents
        line.billed_as_used = items[line.catalog_item_id]&.billed_as_used || false
      end
    end
    line_items.each { _1.quantity = 0 if _1.billed_as_used && !_1.marked_for_destruction? }
  end

  def property_belongs_to_client
    errors.add(:property, "must be one of this client's properties") if property && client && property.client_id != client.id
  end

  def location_source = service_request
end
