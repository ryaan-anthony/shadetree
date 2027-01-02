# INS-01: what needs the office now, for the dashboard. Each group is a count and its top few
# records, each ready to link: new requests, quotes with changes asked for, quotes awaiting an
# answer (oldest first), approved work no job has taken yet (JOB-09), jobs with nothing booked, visits no one is on (#649), today's visits by person, finished jobs not
# yet billed, overdue invoices (oldest first) and erased clients' unpaid invoices (#585). Plus how the month is going.
class ActionDashboard
  TOP = 5

  # path: [route helper, options] for "See all", or nil when there's no such list.
  Group = Data.define(:key, :title, :count, :items, :path) do
    def empty? = count.zero?
  end

  attr_reader :business, :today

  def initialize(business)
    @business = business
    @today = business.today
  end

  def groups
    @groups ||= [
      # #621: a stage switched off in How you work leaves Home, except while it still has something
      # waiting (a client can still answer a quote sent before, review SF4): Home shows only groups
      # with items.
      group(:new_requests, "New requests", ServiceRequest.where(status: "new").includes(:client).order(:created_at, :id), [ :admin_service_requests_path, {} ]),
      texts_to_send, # NTF-09
      group(:changes_requested, "Changes asked for", quotes.where(status: "changes_requested").order(:updated_at, :id), [ :admin_quotes_path, { filter: "changes_requested" } ]),
      group(:awaiting_answer, "Quotes awaiting an answer", Quote.filtered("awaiting", today:).includes(:client).order(:sent_at, :id), [ :admin_quotes_path, { filter: "awaiting" } ]),
      group(:work_not_booked, "Work not booked", quotes.with_work_to_do.includes(:line_items).order(:updated_at, :id), [ :admin_quotes_path, { filter: "approved" } ]),
      group(:to_schedule, "Jobs to schedule", Job.where(status: "unscheduled").includes(:client).order(:created_at, :id), [ :admin_jobs_path, { filter: "unscheduled" } ]),
      unassigned_visits, # #649
      group(:to_invoice, "Ready to invoice", Job.ready_to_invoice.includes(:client).order(:completed_at, :id), [ :admin_jobs_path, { filter: "to_invoice" } ]),
      group(:overdue, "Overdue invoices", Invoice.overdue(today).includes(:client).order(:due_on, :id), [ :admin_invoices_path, { filter: "overdue" } ]),
      group(:refunds_to_review, "Refunds to review", Invoice.refunds_to_review.includes(:client).order(:updated_at, :id), nil), # PAY-09
      # #585: an erased client's unpaid invoices stay until the office voids them or records a payment
      group(:erased_unpaid, "Unpaid, client erased", Invoice.erased_unpaid.includes(:client).order(:sent_at, :id), nil) # no list of just these: each links to its invoice
    ].compact
  end

  # Today's open and done visits, by the people on them ("Not assigned" last).
  def todays_visits
    @todays_visits ||= begin
      visits = Visit.where(scheduled_on: today).where.not(status: "cancelled").includes(:business, :assignees, job: %i[client location]).in_order.to_a
      visits.flat_map { |visit| (visit.assignees.presence || [ nil ]).map { [ _1, visit ] } }
            .group_by(&:first).transform_values { _1.map(&:last) }
            .sort_by { |person, _| person ? [ 0, person.full_name ] : [ 1, "" ] }
    end
  end

  def visits_today_count = todays_visits.flat_map(&:last).uniq.size

  # #289: one person's visits today, for someone who does the field work themselves.
  def visits_today_for(user) = todays_visits.find { |person, _| person == user }&.last || []

  # #289: what clients owe on invoices that are out, per currency, and how much of it is late.
  # Each invoice counts from zero up (Invoice.owed), so an overpaid one doesn't hide another's balance.
  def money_owed = owed[:outstanding].select(&:positive?)
  def money_overdue = owed[:overdue].select(&:positive?)
  def empty? = groups.all?(&:empty?) && todays_visits.empty?

  # This month so far, in the business's time zone.
  def month = today.beginning_of_month..today

  # BIL-02: quotes sent in the usage period, and the plan's limit (nil when unlimited).
  def clients_served_this_period = entitlements.used(:clients_served) # #615
  def client_limit = entitlements.limit(:clients_served)
  def entitlements = @entitlements ||= business.entitlements

  # Of the quotes answered this month, the share approved, by each quote's latest answer (one
  # declined, revised and approved counts once, as approved). Nil when none were answered.
  def approval_rate
    latest = QuoteResponse.where(kind: %w[approved declined], created_at: month_range, change_order_id: nil) # QTE-10: a change order's answer isn't a quote's
                          .select("DISTINCT ON (quote_responses.quote_id) quote_responses.kind")
                          .reorder(Arel.sql("quote_responses.quote_id, quote_responses.created_at DESC, quote_responses.id DESC"))
    kinds = latest.map(&:kind)
    kinds.empty? ? nil : (kinds.count("approved") * 100.0 / kinds.size).round
  end

  # Less refunds and lost disputes (PAY-04).
  def payments_this_month = Payment.where(received_on: month).group(:currency).order(:currency).counted_sum.map { |currency, cents| Money.new(cents.to_i, currency) }

  private

  def quotes = Quote.unarchived.includes(:client)

  # #649: booked visits no one is going to, from today: they're on no one's day. "See all" opens
  # the calendar's "Not assigned" filter on the first one's date.
  def unassigned_visits
    found = group(:unassigned_visits, "Visits with no one assigned", Visit.upcoming(today).unassigned.includes(job: :client).in_order, nil)
    first = found.items.first or return found
    found.with(path: [ :admin_schedule_path, { member: "unassigned", date: first.scheduled_on.iso8601 } ])
  end

  def texts_to_send
    waiting = TextsToSend.new(business).waiting
    Group.new(key: :texts_to_send, title: "Texts to send", count: waiting.size, items: waiting.first(TOP), path: [ :admin_texts_to_send_path, {} ])
  end

  def owed = @owed ||= Invoice.owed(today:)

  def group(key, title, scope, path) = Group.new(key:, title:, count: scope.unscope(:order, :includes).count, items: scope.limit(TOP).to_a, path:)

  def month_range = month.first.in_time_zone(business.time_zone).beginning_of_day..Time.current
end
