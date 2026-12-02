# JOB-10 (QTE-09's figures for a recurring quote): where a series stands in money, for the staff
# quote page and the client's page. Each with tax, from invoices that went out only:
#
#   each             one occurrence: the quote's total (its lines at full quantities, every discount)
#   approved         each × the occurrences approved; nil with no end (it's per occurrence then)
#   not_going_ahead  each × the occurrences that won't happen: skipped, missed, cancelled on their
#                    own, and (with an end) those after a stop
#   billed           what the sent invoices for the series' jobs charged
#   still_expected   the series' jobs' unsent drafts as they stand, plus each live job's work not on
#                    an invoice, priced as its Create invoice would bill it, plus (with an end) each
#                    × the occurrences still to be made. With no end, only what's been made.
#   changes          the balancing row (work added on site, prices changed on invoices), so
#                    approved + changes - not going ahead - billed = still expected
#
# Each occurrence's job is billed on its own (PAY-06), so once every occurrence is billed or not
# going ahead, still expected is $0.
#
# PAY-07: every figure is before deposits (`charged`: a deposit applied on a visit's invoice only
# moves money paid up front); the deposits are their own rows (`deposits`), as on QuoteProgress.
class SeriesProgress
  Totals = Data.define(:each, :approved, :not_going_ahead, :billed, :still_expected, :changes)

  attr_reader :series

  def initialize(series)
    @series = series
    @quote = series.quote
    @jobs = series.jobs.includes(:line_items).to_a
  end

  def totals
    @totals ||= begin
      each = @quote.totals.total.cents
      planned = series.planned_count
      approved = (each * planned if planned)
      dropped = each * not_going_ahead_count
      billed = sent_invoices.sum { _1.charged_document.totals.charged.cents }
      on_invoices = InvoiceLineItem.where(job_line_item_id: live_jobs.flat_map { _1.line_items.map(&:id) }).where.not(invoice_status: "void").distinct.pluck(:job_line_item_id).to_set
      still = drafts.sum { _1.totals.charged.cents } + live_jobs.sum { unbilled_cents(_1, on_invoices) } + (each * to_make_count)
      changes = approved ? billed + still + dropped - approved : 0
      Totals.new(each:, approved:, not_going_ahead: dropped, billed:, still_expected: still, changes:)
    end
  end

  # The occurrences that won't happen: skipped, missed or cancelled up to the last (the end, or the
  # stop), each once, and (with an end) those after a stop. With no end and no stop, up to the cap.
  def not_going_ahead_count
    planned = series.planned_count
    last = series.last_number || planned || JobSeries::MAX_COUNT
    cancelled = @jobs.select { _1.status == "cancelled" }.map(&:occurrence)
    within = (series.skipped + series.missed + cancelled).uniq.count { _1 <= last }
    within + (planned ? planned - last : 0)
  end

  # With an end: the occurrences still to be made (not made, skipped or missed).
  def to_make_count
    last = series.planned_count && series.last_number or return 0
    taken = series.taken_numbers
    (1..last).count { !taken.include?(_1) }
  end

  # PAY-07: the quote's deposits (paid, applied, left), capped by this still expected.
  def deposits = @deposits ||= QuoteDeposits.new(@quote, series_progress: self)

  # The series' work drafts not sent yet.
  def draft_ids = drafts.map(&:id)

  def sent_invoices
    @sent_invoices ||= invoices.select { _1.sent_at }.select { _1.kind == "work" || _1.kind == "progress" }
  end

  private

  def live_jobs = @jobs.reject { _1.status == "cancelled" }

  # The series' invoices that aren't void: its jobs' (each bills its own) and any made from the quote.
  def invoices
    @invoices ||= Invoice.where(quote_id: @quote.id).or(Invoice.where(id: InvoiceJob.where(job_id: @jobs.map(&:id)).select(:invoice_id)))
                         .where.not(status: "void").includes(:line_items, :revisions, credits: :source_invoice).order(:id).to_a
  end

  def drafts = invoices.select { _1.kind == "work" && _1.sent_at.nil? && _1.status == "draft" }

  # A live job's lines on no invoice that isn't void, as its Create invoice would bill them: the
  # whole job when none is billed yet (its total), else those lines alone at its prices and tax.
  # on_invoices: the live jobs' line ids on an invoice that isn't void (one query for them all).
  def unbilled_cents(job, on_invoices)
    left = job.line_items.reject { on_invoices.include?(_1.id) }
    return 0 if left.empty?
    return job.totals.total.cents if left.size == job.line_items.size

    invoice = Invoice.new(business: @quote.business, client: @quote.client, currency: job.currency)
    invoice.copy_pricing_from(job, lines: left)
    invoice.totals(credits: false).total.cents
  end
end
