# QTE-10: a change to an approved quote during the work: quantities, prices, discounts, added
# lines. Built in the quote builder (its lines start as the quote's, keyed by line key), then:
#
# - any added line, raised quantity or price, or smaller discount makes it a change order: sent
#   like a quote (QTE-04) and approved or declined by the client on the quote's page (QTE-05's
#   typed name, terms, evidence and snapshot). Until approved the quote stays as it is; declined,
#   expired (the quote's usual validity from when it's sent) or withdrawn, it lapses;
# - a pure reduction (lower quantities or prices, a new or larger discount, nothing raised) applies
#   at once, and the client is emailed "Your quote was updated" with the old and new total.
#
# Overrun work already done (kind "work_done", for `job`): more done than the quote has (JOB-09),
# lines added on site (#505), or extra found once the job is complete. It's drafted when the work
# is logged; approved, the extra is added to the job as done work while that job is unbilled,
# otherwise billed on its own invoice linked to the job (PAY-06). Declined, nothing is billed.
#
# One change order waits at a time (draft or sent). Applying takes the quote's lock, then this
# row, then its open jobs' by id (and the overrun's job), then the lines (JOB-09's order). Lines
# keep their identity, so claims, jobs and bills stay with them; new prices reach to-do work and
# open jobs, while completed and billed work keeps its price (KeptPrices). Each application keeps
# the version it replaced as a QTE-06 revision.
class QuoteChangeOrder < ApplicationRecord
  include BusinessOwned
  include PricedDocument
  include BuiltDocument

  KINDS = %w[change work_done].freeze
  STATUSES = %w[draft sent approved declined expired withdrawn applied].freeze
  WAITING = %w[draft sent].freeze
  LABELS = { "draft" => "Draft", "sent" => "Waiting for the client", "approved" => "Approved", "declined" => "Declined", "expired" => "Expired",
             "withdrawn" => "Withdrawn", "applied" => "Applied" }.freeze

  class Refused < StandardError; end
  class NotOpen < StandardError; end
  class Changed < StandardError; end

  belongs_to_business_record :quote
  belongs_to_business_record :job, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :sent_by, class_name: "User", optional: true
  belongs_to :applied_by, class_name: "User", optional: true
  has_many :line_items, -> { order(:position, :id) }, class_name: "QuoteChangeOrderLine", foreign_key: :change_order_id, inverse_of: :change_order,
                        dependent: :delete_all, autosave: true
  has_one :response, class_name: "QuoteResponse", foreign_key: :change_order_id, inverse_of: :change_order, dependent: :restrict_with_exception

  normalizes :message, with: ->(value) { value.to_s.strip.presence }
  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :message, length: { maximum: 5_000 }

  scope :waiting, -> { where(status: WAITING) }

  def label = "Change order #{number}"
  def status_label = LABELS.fetch(display_status)
  def draft? = status == "draft"
  def sent? = status == "sent"
  def approved? = status == "approved"
  def declined? = status == "declined"
  def applied? = status == "applied"
  def work_done? = kind == "work_done"
  def waiting? = WAITING.include?(status)
  def expired? = sent? && expires_on.present? && expires_on < quote.business.today
  def display_status = expired? ? "expired" : status
  def open_for_response? = sent? && !expired?
  # Applied to the quote: approved by the client, or a reduction applied straight away.
  def in_effect? = applied_at.present?

  def lapse!
    update_columns(status: "expired", updated_at: Time.current) if expired?
  end

  # --- Starting ---------------------------------------------------------------------------------

  # The waiting draft of the same kind (and job), or a new one from the quote as it stands.
  def self.start!(quote, by:, kind: "change", job: nil)
    transaction do
      Quote.where(id: quote.id).lock.pluck(:id)
      quote.reload
      quote.change_orders.select(&:expired?).each(&:lapse!) # a sent one past its date lapses (never on a page view)
      if (waiting = quote.waiting_change_order)
        return waiting if waiting.draft? && waiting.kind == kind && waiting.job_id == job&.id

        raise Refused, "#{waiting.label} is #{waiting.draft? ? "still a draft" : "waiting for #{quote.client.display_name}'s answer"}. " \
                       "#{waiting.draft? ? "Send it or delete it" : "Wait for the answer, or withdraw it"} first: one change order waits at a time."
      end
      refuse_start!(quote, kind)

      order = new(quote:, business: quote.business, number: where(quote_id: quote.id).maximum(:number).to_i + 1, kind:, job:, created_by: by, currency: quote.currency,
                  tax_rates: quote.tax_rates, prices_include_tax: quote.prices_include_tax, discount_kind: quote.discount_kind,
                  discount_percent: quote.discount_percent, discount_amount_cents: quote.discount_amount_cents,
                  before_snapshot: snapshot_of(quote), before_total_cents: KeptPrices.new(quote).totals.total.cents)
      quote.current_line_items.each { |line| order.line_items.build(line.attributes.slice(*QuoteChangeOrderLine::COPIED).merge("quote_line_item_id" => line.id)) }
      order.save!
      quote.association(:change_orders).reset
      order
    end
  end

  def self.refuse_start!(quote, kind)
    raise Refused, "Only an approved quote can be changed." unless quote.approved?
    raise Refused, "A recurring quote is changed with a new quote." if quote.recurring?
    raise Refused, "This client's details were erased, so nothing more can be sent to them." if quote.client.erased?
    raise Refused, "Restore quote #{quote.number} from the archive first." if quote.archived?
    # Owner, 2026-12-02: extra work a completed job already did is offered even once the quote is closed.
    return if kind == "work_done"

    raise Refused, "Quote #{quote.number} is closed: all its work is done or not going ahead. For more work, start a new quote." if quote.closed?
  end

  # The quote as it stands, with each line's key (QuoteResponse's snapshot, as QTE-06 keeps it).
  def self.snapshot_of(quote)
    snapshot = QuoteResponse.snapshot_of(quote)
    snapshot["lines"].zip(quote.current_line_items) { |row, line| row["key"] = line.key }
    snapshot
  end

  # --- Overrun work already done ------------------------------------------------------------------

  # What `job` did beyond its quote, still to be offered: { quote line => extra quantity } for more
  # done than the quote has (logged work, less what's billed apart for it), and the lines added on
  # site or with Edit items that the quote doesn't have (priced, not "Billed as used" on the quote,
  # not yet in a change order that's waiting or answered; `asked_again` also offers those the
  # client declined).
  WorkDone = Data.define(:raises, :site_lines) do
    def empty? = raises.empty? && site_lines.empty?
  end

  def self.work_done_for(job, asked_again: false)
    # JOB-10: a recurring quote's occurrences don't claim its lines, so they never overrun it.
    return WorkDone.new(raises: {}, site_lines: []) unless job.quote && job.status != "cancelled" && !job.quote.recurring?

    logged = WorkEntry.where(job_id: job.id).group(:job_line_item_id).sum(:quantity)
    # JOB-11: a line with tracked time counts its time only (typed hours from before aren't billed).
    lines = job.line_items.includes(claim: :quote_line_item).to_a
    timed = TimeTracking.time_driven_ids(lines)
    logged.merge!(WorkEntry.where(job_line_item_id: timed.to_a, source: "time").group(:job_line_item_id).sum(:quantity)) if timed.any?
    apart = InvoiceLineItem.final_bills.joins(:invoice).where(invoices: { job_id: job.id }, job_line_item_id: nil).where.not(quote_line_item_id: nil)
                           .group(:quote_line_item_id).sum(:quantity)
    raises = lines.each_with_object({}) do |line, extras|
      next unless (claim = line.claim) && (quote_line = claim.quote_line_item) && (logged.key?(line.id) || claim.overrun_quantity.to_d.positive?)
      next if claim.overrun_quantity.to_d.zero? && timed.include?(line.id) && TimeTracking.mode(line) == "bill_actual" # JOB-11: past the estimate it bills as Extra hours

      room = job.status == "completed" ? line.quantity.to_d : claim.quantity.to_d + quote_line.to_do_quantity
      extra = logged[line.id].to_d - room - apart.fetch(quote_line.id, 0).to_d
      extra = [ extra, claim.overrun_quantity.to_d ].max # typed at completion, kept until approved
      extras[quote_line] = extra if extra.positive?
    end
    statuses = asked_again ? %w[draft sent approved applied] : %w[draft sent approved applied declined]
    covered = QuoteChangeOrderLine.joins(:change_order).where(quote_change_orders: { status: statuses }).where.not(job_line_item_id: nil).pluck(:job_line_item_id)
    site_lines = lines.select { _1.claim.nil? && _1.extra_hours_for_id.nil? && !_1.price_pending && _1.quantity.to_d.positive? && !covered.include?(_1.id) }
    as_used = as_used_job_line_ids(site_lines.map(&:id)) # #642: the quote approved them
    WorkDone.new(raises:, site_lines: site_lines.reject { as_used.include?(_1.id) })
  end

  # #642 (owner, D2, 2026-12-12): on a quote's job, work above the approved quote goes through a
  # change order. A line the job has that the quote doesn't (added on site, or by the office with
  # Edit items) is held off every invoice and off Still expected (PAY-06, QTE-09) until the client
  # approves it, or staff record their approval ("Staff can mark a change approved"): approval
  # claims it onto the quote's new line. Declined, expired or withdrawn, it stays held. Not held:
  # - a "Billed as used" service the quote shows at that price or more (as_used_job_line_ids);
  # - JOB-11's Extra hours line, which bills the quote's hourly line past its estimate;
  # - a recurring quote's occurrences, which can't take a change order (JOB-10);
  # - a line already billed (a final bill, `except_invoice`'s aside), which stays billed.
  # Jobs without a quote bill as entered. Of these job line ids, the ones held.
  def self.held_job_line_ids(ids, except_invoice: nil)
    ids = Array(ids).compact.uniq.sort
    return Set.new if ids.empty?

    billed = InvoiceLineItem.final_bills.where(job_line_item_id: ids)
    billed = billed.where.not(invoice_id: except_invoice.id) if except_invoice
    extra_lines(ids).where.not(id: billed.select(:job_line_item_id)).where.not(id: as_used_scope(ids).select(:id)).pluck(:id).to_set
  end

  # Of these job line ids, the lines of a "Billed as used" service on the job's quote, at no more
  # than the quote's price each: approving the quote approved them (D2).
  def self.as_used_job_line_ids(ids)
    ids = Array(ids).compact.uniq.sort
    ids.empty? ? Set.new : as_used_scope(ids).pluck(:id).to_set
  end

  # A quote's (not recurring) job's lines that the quote doesn't have: no claim, no Extra hours.
  def self.extra_lines(ids)
    JobLineItem.where(id: ids, extra_hours_for_id: nil).where.missing(:claim).joins(:job)
               .where.not(jobs: { quote_id: nil }).where.not(jobs: { quote_id: JobSeries.select(:quote_id) })
  end

  def self.as_used_scope(ids)
    extra_lines(ids).where(<<~SQL.squish)
      EXISTS (SELECT 1 FROM quote_line_items WHERE quote_line_items.quote_id = jobs.quote_id AND quote_line_items.billed_as_used
              AND quote_line_items.catalog_item_id = job_line_items.catalog_item_id AND job_line_items.unit_price_cents <= quote_line_items.unit_price_cents)
    SQL
  end
  private_class_method :extra_lines, :as_used_scope

  # The latest change order that offered each of these job lines: { job line id => change order }.
  def self.offers_for(ids)
    ids = Array(ids).compact.uniq
    return {} if ids.empty?

    QuoteChangeOrderLine.where(job_line_item_id: ids).includes(:change_order).group_by(&:job_line_item_id)
                        .transform_values { |lines| lines.map(&:change_order).max_by(&:number) }
  end

  # Drafts (or brings up to date) the job's overrun change order. `extras` ({ quote line id =>
  # quantity }): more confirmed at completion than the quote had. Nil when there's nothing to offer;
  # Refused when another change order waits.
  def self.draft_work_done!(job, by: nil, extras: {}, asked_again: false)
    found = work_done_for(job, asked_again:)
    raises = found.raises.to_h { [ _1.id, _2 ] }
    extras.each { |id, quantity| raises[id] = [ raises.fetch(id, 0).to_d, quantity.to_d ].max }
    return if raises.empty? && found.site_lines.empty?

    # Under the quote's lock, with the draft read fresh, so two fills at once can't overwrite each
    # other (or fail on a stale row); a draft deleted or sent meanwhile is said, not raised.
    transaction(requires_new: true) do
      Quote.where(id: job.quote_id).lock.pluck(:id)
      order = start!(job.quote, by:, kind: "work_done", job:)
      order.lock!
      raise Refused, "#{order.label} was sent meanwhile. Offer the rest once it's answered." unless order.draft?

      order.fill_work_done!(raises, found.site_lines)
      order
    end
  rescue ActiveRecord::RecordNotFound, ActiveRecord::StaleObjectError
    raise Refused, "The change order was changed by someone else meanwhile. Try again."
  end

  def fill_work_done!(raises, site_lines)
    return unless draft?

    raises.each do |quote_line_id, extra|
      line = line_items.find { _1.quote_line_item_id == quote_line_id } or next
      quote_line = QuoteLineItem.find(quote_line_id)
      line.quantity = [ line.quantity.to_d, quote_line.quantity.to_d + extra.to_d ].max
    end
    position = line_items.map(&:position).max.to_i
    site_lines.each do |job_line|
      next if line_items.any? { _1.job_line_item_id == job_line.id }

      line_items.build(job_line.attributes.slice(*%w[name description quantity unit unit_price_cents taxable catalog_item_id])
                               .merge("key" => SecureRandom.uuid, "position" => position += 1, "job_line_item_id" => job_line.id,
                                      "discount_kind" => (job_line.discount_kind if job_line.discount_kind == "percent"), "discount_percent" => (job_line.discount_percent if job_line.discount_kind == "percent")))
    end
    save!
  end

  # --- The builder ----------------------------------------------------------------------------------

  # The builder's rows. The quote's lines can't be removed here (one missing is kept as it was), and
  # keep their name, description, unit and tax as approved: a change is to quantities, prices and
  # discounts.
  def assign_rows(rows)
    rows = Array(rows).map { _1.to_h.stringify_keys }
    given = rows.map { _1["key"].to_s }
    kept = line_items.select { _1.quote_line_item_id && !given.include?(_1.key) }
    rows += kept.map { { "key" => _1.key } }
    sync_line_items(rows)
    by_id = quote.line_items.index_by(&:id)
    line_items.each do |line|
      next unless line.quote_line_item_id && (source = by_id[line.quote_line_item_id])

      line.assign_attributes(source.attributes.slice(*QuoteChangeOrderLine::KEPT))
    end
  end

  def existing_lines = current_line_items.select(&:quote_line_item_id)
  def added_lines = current_line_items.reject(&:quote_line_item_id)

  # --- What changed -----------------------------------------------------------------------------

  # One line's change from the version it would replace: [from, to] pairs, nil when unchanged.
  # raised: an added line, a raised quantity or price, or a smaller discount.
  Diff = Data.define(:key, :name, :added, :quantity, :price, :discount, :raised) do
    def lowered? = !raised
  end

  def before_lines = @before_lines ||= Array(before_snapshot["lines"]).index_by { _1["key"] }

  def diffs
    current_line_items.filter_map do |line|
      old = before_lines[line.key]
      if old.nil?
        next unless line.quantity.to_d.positive?

        next Diff.new(key: line.key, name: line.name.presence || "Item", added: true, quantity: [ 0, line.quantity.to_d ], price: nil, discount: nil, raised: true)
      end
      quantity = [ old["quantity"].to_d, line.quantity.to_d ]
      price = [ old["unit_price_cents"].to_i, line.unit_price_cents.to_i ]
      discount = [ [ old["discount_kind"], old["discount_value"].presence ], [ line.discount_kind, line.discount_value.presence&.to_s ] ]
      discount = nil if discount_same?(*discount)
      quantity = nil if quantity.uniq.one?
      price = nil if price.uniq.one?
      next unless quantity || price || discount

      gross = (line.unit_price_cents.to_i * line.quantity.to_d).round
      raised = (quantity && quantity[1] > quantity[0]) || (price && price[1] > price[0]) ||
               (discount && off_cents(*discount[1], gross) < off_cents(*discount[0], gross))
      Diff.new(key: line.key, name: line.name.presence || "Item", added: false, quantity:, price:, discount:, raised: raised || false)
    end
  end

  # The quote's own discount: [from, to] ([kind, value] each), nil when unchanged.
  def quote_discount_change
    from = [ before_snapshot.dig("discount", "kind"), before_snapshot.dig("discount", "value").presence ]
    to = [ discount_kind, discount_value.presence&.to_s ]
    [ from, to ] unless discount_same?(from, to)
  end

  def quote_discount_lowered?
    (change = quote_discount_change) or return false
    subtotal = totals.subtotal.cents
    off_cents(*change[1], subtotal) < off_cents(*change[0], subtotal)
  end

  def changed? = diffs.any? || quote_discount_change.present?

  # Anything added or raised: the client approves it first.
  def needs_approval? = diffs.any?(&:raised) || quote_discount_lowered?

  # Only lower: it applies at once.
  def reduction? = changed? && !needs_approval?

  # What the change does, in short ("2 trees added"; the client page and timeline).
  def summary
    items = diffs.map do |diff|
      if diff.added then "#{diff.name} added#{" (#{QuoteWork.number(diff.quantity[1])})" unless diff.quantity[1] == 1}"
      else
        parts = []
        parts << "#{QuoteWork.number(diff.quantity[0])} to #{QuoteWork.number(diff.quantity[1])}" if diff.quantity
        parts << "price #{money(diff.price[0])} to #{money(diff.price[1])}" if diff.price
        parts << "discount #{discount_words(*diff.discount[0])} to #{discount_words(*diff.discount[1])}" if diff.discount
        "#{diff.name}: #{parts.join(", ")}"
      end
    end
    items << "quote discount #{discount_words(*quote_discount_change[0])} to #{discount_words(*quote_discount_change[1])}" if quote_discount_change
    items
  end

  # Staff: which quantities a new price reaches ("New price for 6 of 10; 4 done or billed keep
  # $100.00"), for each line whose price or discount changes and some of which is done or billed.
  def price_reach
    return [] if in_effect?

    diffs.select { _1.price || _1.discount }.filter_map do |diff|
      line = current_line_items.find { _1.key == diff.key } or next
      kept = proposal_prices.kept_quantity(line)
      next unless kept.positive?

      "#{diff.name}: the new price is for #{QuoteWork.number([ line.quantity.to_d - kept, 0 ].max)} of #{QuoteWork.number(line.quantity)}; " \
        "#{QuoteWork.number(kept)} done or billed keep#{"s" if kept == 1} the price #{kept == 1 ? "it" : "they"} had"
    end
  end

  # For the client: work done or billed at another price than the line now shows, so the lines
  # (at the new prices) and the total (at the prices kept) add up ("Tree removal: 4 done or billed
  # keep their price of $100.00").
  def kept_notes
    return [] if in_effect?

    current_line_items.filter_map do |line|
      quantity, prices = proposal_prices.kept_of(line)
      next unless quantity.positive?

      price = prices.map { |cents, percent| "#{money(cents)}#{" less #{QuoteWork.number(percent)}%" if percent}" }.uniq.to_sentence
      "#{line.name.presence || "Item"}: #{QuoteWork.number(quantity)} done or billed keep#{"s" if quantity == 1} #{quantity == 1 ? "its" : "their"} price of #{price}"
    end
  end

  # The proposal valued as it would apply (KeptPrices): done and billed work at the price it keeps,
  # the rest at the new prices. What the client approves and the totals they're shown.
  def proposal_prices = @proposal_prices ||= KeptPrices.new(quote, lines: current_line_items, discount: pricing_discount, proposal: true)
  def kept_totals = proposal_prices.totals
  def kept_total = Money.new(after_total_cents || kept_totals.total.cents, currency)
  def before_total = Money.new(before_total_cents, currency)

  def reload(*)
    @proposal_prices = nil
    @before_lines = nil
    super
  end

  # The total it would make (the quote's document total, as the quote shows it).
  # Once applied, as it applied; until then, as it would apply now.
  def total_change_cents = (after_total_cents || kept_totals.total.cents) - before_total_cents

  # Why it can't go out or apply now, against the quote's lines as they stand (locked when applying).
  def problems(lines = quote.line_items.reload.to_a)
    found = []
    by_id = lines.index_by(&:id)
    existing = existing_lines.index_by(&:quote_line_item_id)
    lines.each do |line|
      found << "#{line.name.presence || "Item"} can't be removed here. Lower it, or mark its work Not going ahead on the quote." unless existing.key?(line.id)
    end
    existing.each do |id, proposed|
      line = by_id[id] or next
      # #642: a "Billed as used" line approves a price each; a job bills what it uses (CAT-03).
      found << "#{line.name.presence || "Item"} is billed as used, so its quantity stays as it is." if line.billed_as_used && proposed.quantity.to_d != line.quantity.to_d
      floor = line.claimed_quantity.to_d + line.not_going_ahead_quantity.to_d
      if proposed.quantity.to_d < floor
        found << "#{line.name.presence || "Item"} can't go below #{QuoteWork.number(floor)}: that much is booked, done, billed or not going ahead. " \
                 "To drop work, use Not going ahead on the quote."
      end
      next unless work_done?

      old = before_lines[proposed.key]
      if old && (proposed.quantity.to_d < old["quantity"].to_d || proposed.unit_price_cents.to_i != old["unit_price_cents"].to_i ||
                 !discount_same?([ old["discount_kind"], old["discount_value"].presence ], [ proposed.discount_kind, proposed.discount_value.presence&.to_s ]))
        found << "#{line.name.presence || "Item"}: extra work done only adds. To change prices or lower anything, use Change quote."
      end
    end
    found.concat(billing_problems(by_id)) if found.empty?
    found << "Extra work done only adds. To change the quote's discount, use Change quote." if work_done? && quote_discount_change
    found << unnamed_lines_problem if unnamed_lines_problem
    found << "Nothing has changed yet." if found.empty? && !changed?
    found
  end

  # --- Sending and answering -------------------------------------------------------------------------

  # QTE-04: sent (or sent again) to the client, by email or as a link. Valid for the quote's usual
  # period from the first send; it never counts toward the plan's quotes (owner, 2026-11-22).
  def mark_sent!(by:, channel:)
    transaction do
      Quote.where(id: quote_id).lock.pluck(:id)
      lock!
      raise Refused, "#{label} can't be sent now." unless (draft? || sent?) && !expired?
      raise Refused, "This client's details were erased, so nothing more can be sent to them." if quote.client.erased?
      raise Refused, "#{label} is for quote #{quote.number}, which isn't approved." unless quote.approved?

      found = problems
      raise Refused, found.first if found.any?
      raise Refused, "#{label} only lowers the quote, so it applies straight away: use Apply." unless needs_approval?

      first = draft?
      if first
        days = business.quote_expiry_days.to_i
        update!(status: "sent", sent_at: Time.current, sent_by: by, expires_on: (business.today + days.days if days.positive?))
        ClientEvent.record!(quote.client, :change_order_sent, subject: quote, by:, channel:, number:, total: money(total_change_cents, sign: true)) # CLI-05
      end
      QuoteEvent.record!(quote, :change_order_sent, by:, number:, channel:, **(first ? {} : { again: true }))
      link = quote.client_link!
      # The link outlives the answer's date (with the quote's usual grace), so the client can answer.
      until_date = expires_on && (expires_on.in_time_zone(business.time_zone).end_of_day + Quote::CLIENT_LINK_GRACE)
      link.update_columns(expires_at: until_date) if until_date && link.expires_at && link.expires_at < until_date
      link
    end
  end

  # QTE-05 for a change order: the client approves (typed name, terms) or declines (optional reason)
  # through the quote's link, against the version the page showed. Approved, it applies at once,
  # under the same locks. Once only: the row is locked and must still be open.
  # `by`: staff recording an approval the client gave by phone, with who approved and a note, when the
  # business allows it ("Staff can mark a change approved for the client", owner 2026-12-02).
  def record_response!(action, link: nil, by: nil, version: nil, **attributes)
    kind = { approve: "approved", decline: "declined" }.fetch(action.to_sym)
    raise NotOpen, "Staff can only mark a change approved." if by && kind != "approved"
    raise NotOpen, "Your settings don't let staff mark a change approved for the client." if by && !business.staff_approve_change_orders

    transaction do
      Quote.where(id: quote_id).lock.pluck(:id)
      lock!
      quote.reload
      raise NotOpen, "This change isn't open for an answer." unless open_for_response? && quote.approved? && !quote.client.erased?
      raise Changed, "This change was updated after you opened it." if version && version.to_i != lock_version

      response = QuoteResponse.create!(business:, quote:, change_order: self, kind:, client_link: link, recorded_by: by, quote_version: quote.lock_version,
                                       revision: quote.revision, **attributes)
      update!(status: kind, decided_at: Time.current)
      ClientEvent.record!(quote.client, "change_order_#{kind}", subject: quote, by:, number:, via: by ? "staff" : "client") # CLI-05
      apply!(by:) if kind == "approved"
      response
    end
  end

  # Staff: a reduction, applied now; the client is emailed by the caller (`updated_email!`).
  def apply_reduction!(by:)
    transaction do
      Quote.where(id: quote_id).lock.pluck(:id)
      lock!
      raise Refused, "#{label} was already #{status_label.downcase}." unless draft?
      raise Refused, "#{label} adds or raises something, so it goes to the client to approve: send it." if needs_approval?

      apply!(by:)
    end
  end

  def withdraw!(by:)
    transaction do
      Quote.where(id: quote_id).lock.pluck(:id)
      lock!
      raise Refused, "Only a change order waiting for the client can be withdrawn." unless sent?

      update!(status: "withdrawn", decided_at: Time.current)
      QuoteEvent.record!(quote, :change_order_withdrawn, by:, number:)
    end
  end

  # What a client approves: the proposed version, its changes and totals (QuoteResponse keeps it,
  # with its digest).
  def snapshot
    result = totals
    applies = kept_totals
    {
      "quote" => quote.number, "change_order" => number, "kind" => kind, "currency" => currency, "client" => quote.client.display_name,
      "sent_at" => sent_at&.iso8601, "expires_on" => expires_on&.iso8601, "message" => message, "prices_include_tax" => prices_include_tax,
      "tax_rates" => tax_rates, "discount" => { "kind" => discount_kind, "value" => discount_value&.to_s },
      "lines" => current_line_items.each_with_index.map do |line, index|
        { "key" => line.key, "name" => line.name, "description" => line.description, "quantity" => line.quantity.to_d.to_s("F"), "unit" => line.unit,
          "unit_price_cents" => line.unit_price_cents, "taxable" => line.taxable, "discount_kind" => line.discount_kind,
          "discount_value" => line.discount_value&.to_s, "amount_cents" => result.lines[index].subtotal.cents }
      end,
      "changes" => summary, "kept" => kept_notes, "total_before_cents" => before_total_cents,
      # What applies: done and billed work keeps its price (KeptPrices), so this is the new total.
      "totals" => { "subtotal_cents" => applies.subtotal.cents, "tax_cents" => applies.tax_total.cents, "total_cents" => applies.total.cents },
      "terms" => quote.terms
    }
  end

  private

  # Writes the change to the quote. The caller holds the quote's lock and this row's.
  def apply!(by:)
    open_jobs = quote.jobs.where(status: Job::OPEN_STATUSES).ids
    lines = QuoteWork.lock!(quote_id, jobs: (open_jobs + [ job_id ]).compact.uniq)
    quote.reload
    found = problems(lines.values)
    raise Refused, found.first if found.any?

    before = self.class.snapshot_of(quote)
    self.after_total_cents = kept_totals.total.cents # the history keeps the total it applied at
    repriced = []
    existing_lines.each do |proposed|
      line = lines.fetch(proposed.quote_line_item_id)
      if price_changed?(line, proposed)
        keep_prices!(line)
        repriced << line
      end
      line.assign_attributes(quantity: proposed.quantity, unit_price_cents: proposed.unit_price_cents, discount_kind: proposed.discount_kind,
                             discount_percent: proposed.discount_percent, discount_amount_cents: proposed.discount_amount_cents)
      save_line!(line)
    end
    position = lines.values.map(&:position).max.to_i
    added = added_lines.select { _1.quantity.to_d.positive? }.map do |proposed|
      line = quote.line_items.build(proposed.attributes.slice(*QuoteChangeOrderLine::COPIED).merge("position" => position += 1))
      save_line!(line)
      [ proposed, line ]
    end
    quote.assign_attributes(discount_kind:, discount_percent:, discount_amount_cents:)
    quote.revisions.create!(business:, number: quote.revision, snapshot: before, status: "approved", sent_at: quote.sent_at, revised_by: by)
    quote.revision += 1
    quote.line_items.reset
    quote.save!(validate: false)
    reprice_open_jobs!(repriced, open_jobs)
    give_work_to_job!(added, by:) if work_done?
    update!(applied_at: Time.current, applied_by: by, status: (approved? ? "approved" : "applied"))
    QuoteEvent.record!(quote, :change_order_applied, by:, number:)
    ClientEvent.record!(quote.client, :quote_changed, subject: quote, by:, number:, changes: summary,
                                                      total: money(total_change_cents, sign: true)) # CLI-05
    quote.refresh_progress!(by:) # the jobs' Values, "2 of 3 done" and Closed (QTE-09)
  end

  # The billing limits (PAY-06, PAY-08): a line can't end up worth less than what's billed on it,
  # finals and progress (its own and its jobs'); an open job's line not below the progress billed on
  # it; and a new price has to reach some work (done and billed work keeps the price it had).
  def billing_problems(by_id)
    ledger = nil
    found = []
    existing_lines.each do |proposed|
      line = by_id[proposed.quote_line_item_id] or next
      repriced = price_changed?(line, proposed)
      next unless repriced || proposed.quantity.to_d < line.quantity.to_d

      name = line.name.presence || "Item"
      if repriced && proposed.quantity.to_d.positive? && proposal_prices.kept_quantity(proposed) >= proposed.quantity.to_d
        found << "#{name}: all of it is done or billed, so a new price wouldn't change what the client pays. Leave its price as it is."
        next
      end
      ledger ||= BillingLedger.new(quote:)
      probe = line.dup
      probe.id = line.id
      probe.assign_attributes(quantity: proposed.quantity, unit_price_cents: proposed.unit_price_cents, discount_kind: proposed.discount_kind,
                              discount_percent: proposed.discount_percent, discount_amount_cents: proposed.discount_amount_cents)
      if ledger.room_if(probe).negative?
        found << "#{name} is already billed for more than it would then be worth (on final or progress invoices). Void that invoice first, or keep it higher."
        next
      end
      found.concat(job_progress_problems(line, proposed, ledger)) if repriced
    end
    found.concat(quote_billed_problems(ledger || BillingLedger.new(quote:))) if found.empty? && changed?
    found.concat(deposit_problems) if found.empty? && changed?
    found
  end

  # PAY-07: a change that lowers the quote can't leave deposit money the client has paid, and that
  # isn't taken off an invoice yet, worth more than what's still expected; refund some of it first.
  def deposit_problems
    return [] if quote.recurring?

    deposits = QuoteDeposits.new(quote)
    held = deposits.deposits.sum(&:left)
    lowered_by = KeptPrices.new(quote).totals.total.cents - kept_totals.total.cents
    return [] unless held.positive? && lowered_by.positive?

    still = deposits.still_expected_cents - lowered_by
    return [] unless still < held

    [ "The client has paid #{Money.new(held, currency).format} in deposits not yet taken off an invoice, more than the quote " \
      "would still expect (#{Money.new([ still, 0 ].max, currency).format}). Refund part of the deposit first, or make the cut smaller." ]
  end

  # The whole quote (a larger quote discount, or cuts together): what it would then be worth, net
  # before tax, can't go below what's billed on it, when the change lowers it.
  def quote_billed_problems(ledger)
    after = kept_totals
    net = after.subtotal.cents - after.discount.cents
    now = KeptPrices.new(quote).totals
    return [] unless net < now.subtotal.cents - now.discount.cents && net < ledger.billed_net_cents

    [ "Quote #{quote.number} is already billed #{Money.new(ledger.billed_net_cents, currency).format}#{" before tax" unless quote.prices_include_tax}, more than it would then be worth " \
      "(#{Money.new(net, currency).format}). Void or lower those invoices first, or make the discount smaller." ]
  end

  # An open job's line taking the new price can't go below the progress billed on it.
  def job_progress_problems(line, proposed, ledger)
    claims = JobClaim.where(quote_line_item_id: line.id, job_id: quote.jobs.where(status: Job::OPEN_STATUSES).select(:id)).where.not(job_line_item_id: nil)
                     .includes(:job, :job_line_item).to_a
    billed = WorkBilling.billed_job_line_ids(claims.map(&:job_line_item_id))
    claims.reject { billed.include?(_1.job_line_item_id) }.filter_map do |claim|
      trial = claim.job_line_item.dup
      trial.unit_price_cents = proposed.unit_price_cents
      trial.set_discount(nil, nil)
      trial.assign_attributes(discount_kind: "percent", discount_percent: proposed.discount_percent) if proposed.discount_kind == "percent"
      held = ledger.held_on_job_line(claim.job_line_item)
      next unless held.positive? && BillingLedger.subtotal_cents(trial, currency) < held

      "#{claim.job_line_item.name} on #{claim.job.number} has #{Money.new(held, currency).format} of progress billed, more than it would then be worth. Void that invoice first."
    end
  end

  def save_line!(line)
    QuoteLineItem.transaction(requires_new: true) { line.save! }
  rescue ActiveRecord::CheckViolation
    raise Refused, "#{line.name.presence || "Item"} can't go below what's booked, done, billed or not going ahead."
  end

  def price_changed?(line, proposed)
    line.unit_price_cents.to_i != proposed.unit_price_cents.to_i ||
      !discount_same?([ line.discount_kind, line.discount_value.presence&.to_s ], [ proposed.discount_kind, proposed.discount_value.presence&.to_s ])
  end

  # Completed and billed work keeps the price it had (owner, 2026-11-22): its claims remember it,
  # once (a later change keeps the first price the work had).
  def keep_prices!(line)
    percent = line.discount_kind == "percent" ? line.discount_percent.to_d : 0
    JobClaim.where(quote_line_item_id: line.id, kept_unit_price_cents: nil).includes(:job, :invoice_line_item).each do |claim|
      kept = claim.job_id ? claim.job.status == "completed" : claim.invoice_line_item && claim.invoice_line_item.invoice_status != "void"
      claim.update_columns(kept_unit_price_cents: line.unit_price_cents.to_i, kept_discount_percent: percent) if kept
    end
  end

  # New prices reach open jobs' lines (not ones billed: those stay until the invoice is voided); a
  # job carries a percent discount, never a fixed one (PAY-08 shares it).
  def reprice_open_jobs!(repriced, open_jobs)
    return if repriced.empty? || open_jobs.empty?

    by_id = repriced.index_by(&:id)
    claims = JobClaim.where(job_id: open_jobs, quote_line_item_id: by_id.keys).where.not(job_line_item_id: nil).includes(:job_line_item).to_a
    billed = WorkBilling.billed_job_line_ids(claims.map(&:job_line_item_id))
    claims.reject { billed.include?(_1.job_line_item_id) }.each do |claim|
      line = by_id.fetch(claim.quote_line_item_id)
      job_line = claim.job_line_item
      job_line.unit_price_cents = line.unit_price_cents
      job_line.set_discount(nil, nil)
      job_line.assign_attributes(discount_kind: "percent", discount_percent: line.discount_percent) if line.discount_kind == "percent"
      held = InvoiceLineItem.where(job_line_item_id: job_line.id, final: false).where.not(invoice_status: "void").includes(invoice: %i[line_items revisions])
                            .sum { _1.invoice.charged_by_key.fetch(_1.key, 0) }
      if held.positive? && BillingLedger.subtotal_cents(job_line, line.quote.currency) < held
        raise Refused, "#{job_line.name} has #{Money.new(held, currency).format} of progress billed, more than it would now be worth. Void that invoice first."
      end
      job_line.save!
      claim.update_columns(kept_unit_price_cents: nil, kept_discount_percent: nil) # it has the new price now (KeptPrices)
    end
  end

  # Overrun work: added to the job that did it while that job is unbilled; otherwise billed on its
  # own invoice, linked to the job (owner, 2026-11-22). A line added on site that's now on the quote
  # is the job's share of it, as it is.
  def give_work_to_job!(added, by:)
    deltas = existing_lines.filter_map do |proposed|
      extra = proposed.quantity.to_d - before_lines.dig(proposed.key, "quantity").to_d
      [ QuoteLineItem.find(proposed.quote_line_item_id), extra ] if extra.positive?
    end
    added.each do |proposed, line|
      site = proposed.job_line_item_id && job.line_items.find_by(id: proposed.job_line_item_id)
      if site && site.claim.nil?
        quantity = [ line.quantity.to_d, site.quantity.to_d ].min
        JobClaim.create!(business:, job:, quote_line_item: line, job_line_item: site, quantity:)
        QuoteWork.bump!(line, quantity)
      else
        deltas << [ line, line.quantity.to_d ]
      end
    end
    return if deltas.empty?

    # Billed on its own invoice when the job was invoiced, or when the job's share of the line keeps
    # an older price (the extra is at the current price; KeptPrices).
    invoiced = job.invoices.where.not(status: "void").exists?
    apart, to_job = deltas.map { |line, extra| [ line.reload, extra ] }.partition { |line, _| invoiced || kept_apart?(line) }
    to_job.each { |line, extra| add_done_work!(line, extra) }
    bill_apart!(apart, by:) if apart.any?
    # What completion recorded as more than the quote had is answered by this much.
    deltas.each do |line, extra|
      claim = job.claims.find_by(quote_line_item_id: line.id) or next
      claim.update_columns(overrun_quantity: [ claim.overrun_quantity.to_d - extra, 0 ].max) if claim.overrun_quantity.to_d.positive?
    end
  end

  def kept_apart?(line)
    claim = job.claims.find_by(quote_line_item_id: line.id)
    claim&.kept_unit_price_cents.present? && claim.kept_unit_price_cents.to_i != line.unit_price_cents.to_i
  end

  def add_done_work!(line, extra)
    claim = job.claims.find_by(quote_line_item_id: line.id)
    if (job_line = claim&.job_line_item)
      claim.update!(quantity: claim.quantity.to_d + extra)
      QuoteWork.bump!(line, extra)
      job_line.update_columns(quantity: job_line.quantity.to_d + extra, booked_quantity: (job_line.booked_quantity.to_d + extra if job_line.booked_quantity),
                              updated_at: Time.current)
    else
      job_line = job.line_items.create!(line.attributes.slice(*JobLineItem::COPIED).merge("quantity" => extra, "name" => line.name.presence || "Item",
                                                                                         "position" => job.line_items.maximum(:position).to_i + 1,
                                                                                         "booked_quantity" => (extra if job.status == "completed")))
      job_line.update!(discount_kind: nil, discount_amount_cents: nil) if job_line.discount_kind == "amount"
      QuoteWork.claim!(job, line, extra, job_line:)
    end
  end

  def bill_apart!(deltas, by:)
    invoice = Invoice.new(client: quote.client, property: job.property || quote.property, quote:, job:, created_by: by,
                          title: "Extra work on #{job.number}", currency: quote.currency)
    invoice.copy_pricing_from(job, lines: [])
    WorkBilling.quote_discount_off!(invoice)
    items = invoice.sync_line_items(BuiltDocument.rows_from(deltas.map(&:first)))
    items.zip(deltas) do |item, (line, extra)|
      item.assign_attributes(quantity: extra, quote_line_item_id: line.id, final: true)
      item.set_discount(nil, nil) if item.discount_kind == "amount"
    end
    invoice.save!
    invoice.record!(:created, by:, from: "quote", number: quote.number)
  end

  def discount_same?(from, to)
    normal = ->((kind, value)) { value.blank? || value.to_d.zero? ? [ nil, nil ] : [ kind, value.to_d ] }
    normal.(from) == normal.(to)
  end

  def off_cents(kind, value, base)
    return 0 if value.blank?

    case kind
    when "percent" then (base * value.to_d / 100).round
    when "amount" then [ (value.to_d * 100).round, base ].min
    else 0
    end
  end

  def discount_words(kind, value)
    return "none" if value.blank? || value.to_d.zero?

    kind == "percent" ? "#{QuoteWork.number(value)}%" : Money.new((value.to_d * 100).round, currency).format
  end

  def money(cents, sign: false)
    text = Money.new(cents.abs, currency).format
    sign ? "#{cents.negative? ? "−" : "+"}#{text}" : text
  end
end
