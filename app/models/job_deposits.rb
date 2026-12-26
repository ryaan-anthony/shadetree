# #645 (owner, D1, 2026-12-12): a job without a quote takes deposits too, by PAY-07's rules
# (QuoteDeposits): money up front, at most the job's value less what's billed and deposits not yet
# applied, untaxed, due on receipt; the job's work invoices take off what's been paid of them,
# oldest first, after tax. Read under PAY-06's lock (the job's).
class JobDeposits < QuoteDeposits
  def initialize(job, except: nil)
    super
  end

  def job = quote

  def deposit_invoices = Invoice.where(job_id: job.id, quote_id: nil, kind: "deposit")

  # Nothing more will come off the deposits: the job is completed or cancelled and nothing is left to bill.
  def finished?(_left) = !work_to_come?

  # Once all the work is on invoices, the drafts' own amounts (prices can change on them).
  def coming_cents
    drafts = work_invoices.select { _1.kind == "work" && _1.sent_at.nil? }
    drafts.any? && !WorkBilling.billable?(job) ? drafts.sum { _1.totals.charged.cents } : still_expected_cents
  end

  def rounding_cents = 0

  # The job's value less what its work and progress invoices that went out charged, before deposits.
  def still_expected_cents
    @still_expected_cents ||= [ job.totals.total.cents - work_invoices.select(&:sent_at).sum { _1.charged_document.totals.charged.cents }, 0 ].max
  end

  # A work invoice is still to come: the job is open, has work to bill, or has a work draft (`besides`: but that one).
  def work_to_come?(besides: nil)
    job.open? || WorkBilling.billable?(job) || work_invoices.any? { _1.kind == "work" && _1.sent_at.nil? && _1.id != besides&.id }
  end

  def work_under_way? = WorkBilling.work_under_way?(job:, quote: nil)

  private

  def work_invoices
    @work_invoices ||= Invoice.where(id: InvoiceJob.where(job_id: job.id).select(:invoice_id), kind: %w[work progress]).where.not(status: "void")
                              .includes(:revisions, :line_items, :credits).to_a
  end
end
