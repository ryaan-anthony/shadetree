# PAY-07: an approved quote's deposits. A deposit is an invoice against the quote (kind "deposit",
# one untaxed line, "Deposit for Q-0004"), not tied to any work. Work invoices for the quote (job
# and quote alike, never progress invoices) apply what's been paid of its deposits and not yet
# applied, after tax and after PAY-08's pre-tax credits, oldest deposit first, up to their total
# due (InvoiceCredit kind "deposit", BillingCredits#work_out_deposit_credits).
#
# Per deposit, from invoices that went out and aren't void:
#
#   paid         what's been paid of it (refunds and lost disputes don't count, PAY-04)
#   applied      its deposit credits on work invoices, less take-backs (credits and take-back invoices)
#   left         paid − applied, never below zero: what the next work invoice can take
#   over_applied applied − paid, never below zero: a refund after it was applied. Sent invoices
#                don't change; the next work invoice takes it back ("Deposit refunded +$X"), or
#                with no work invoice left to come, Take back makes a take-back invoice for it.
#
# The cap: a new deposit is at most QTE-09's still expected (`QuoteProgress#still_expected_cents`,
# before deposits) less deposits not yet applied (what each asks for, paid or not, less what's
# been applied of it). JOB-10: for a recurring quote, still expected is the occurrences left at
# the per-occurrence total, or one occurrence when the series has no end (`series_still_expected`).
#
# Read under PAY-06's lock (the quote's) wherever it decides money: taking a deposit, a take-back,
# a work invoice's credits at each save and at send, a payment.
class QuoteDeposits
  class Refused < StandardError; end

  Deposit = Data.define(:invoice, :amount, :paid, :applied) do
    def left = invoice.sent_at ? [ paid - applied, 0 ].max : 0
    def over_applied = [ applied - paid, 0 ].max
    # What the cap still counts: what it asks for, less what's been applied of it.
    def unapplied = [ amount - applied, 0 ].max
  end

  # Cents. asked: what the sent deposits ask for; paid, applied, left and over_applied, summed
  # (left and over_applied deposit by deposit); unused: left once the quote is closed.
  Summary = Data.define(:count, :asked, :paid, :applied, :left, :over_applied, :unused) do
    def any? = count.positive?
  end

  attr_reader :quote

  # except: the invoice being worked out or checked (its own credits and amount aren't counted).
  # progress: the page's QuoteProgress, when it has one already (never under a lock: it's read fresh).
  def initialize(quote, except: nil, progress: nil)
    @quote = quote
    @except_id = except&.id
    @progress = progress
  end

  # The quote's deposits that aren't void, drafts too (they hold room under the cap), oldest first.
  def deposits
    @deposits ||= begin
      invoices = Invoice.where(quote_id: quote.id, kind: "deposit").where.not(status: "void").where.not(id: @except_id).order(:id).to_a
      ids = invoices.map(&:id)
      credits = InvoiceCredit.counted.where(source_invoice_id: ids, kind: InvoiceCredit::AFTER_TAX).where.not(invoice_id: @except_id)
                             .group(:source_invoice_id, :kind).sum(:amount_cents)
      # A take-back invoice not yet sent holds what it takes back, so a work draft doesn't take it too.
      take_backs = Invoice.where(deposit_invoice_id: ids, kind: "take_back").where.not(status: "void").where.not(id: @except_id).group(:deposit_invoice_id).sum(:total_cents)
      invoices.map do |invoice|
        applied = credits.fetch([ invoice.id, "deposit" ], 0) - credits.fetch([ invoice.id, "take_back" ], 0) - take_backs.fetch(invoice.id, 0)
        Deposit.new(invoice:, amount: invoice.total_cents.to_i, paid: invoice.sent_at ? invoice.amount_paid_cents.to_i : 0, applied:)
      end
    end
  end

  def any? = deposits.any?

  def summary
    @summary ||= begin
      sent = deposits.select { _1.invoice.sent_at }
      left = sent.sum(&:left)
      Summary.new(count: sent.size, asked: sent.sum(&:amount), paid: sent.sum(&:paid), applied: sent.sum(&:applied), left:,
                  over_applied: sent.sum(&:over_applied), unused: quote.closed? ? left : 0)
    end
  end

  # --- The cap ----------------------------------------------------------------------------

  # What the client is still expected to pay for the quote's work (QTE-09), before deposits.
  def still_expected_cents
    @still_expected_cents ||= quote.recurring? ? series_still_expected_cents : progress.still_expected_cents
  end

  # JOB-10: a series' still expected is its occurrences left (not yet billed or skipped) at the
  # per-occurrence total (a fixed discount applies to each in full), or the first one when it has no
  # end. JOB-10 supplies `quote.series` answering `occurrences_left` (an Integer, nil with no end).
  def series_still_expected_cents
    each = quote.totals.total.cents
    left = quote.try(:series)&.occurrences_left
    left.nil? ? each : each * [ left.to_i, 0 ].max
  end

  # Deposits not yet applied: what each asks for, paid or not, less what's been applied of it.
  def unapplied_cents = deposits.sum(&:unapplied)

  # The most a new deposit can be.
  def room_cents = [ still_expected_cents - unapplied_cents, 0 ].max

  # --- Credits on a work invoice ----------------------------------------------------------

  # InvoiceCredit attributes for a work invoice whose total due before deposits is `cap` cents:
  # each deposit's left, oldest first, until the cap is used; then each over-applied deposit taken
  # back in full. Positions follow the pre-tax credits'.
  def credits_for(cap, position: 0)
    applied = deposits.filter_map do |deposit|
      amount = [ deposit.left, cap ].min
      next unless amount.positive?

      cap -= amount
      [ "deposit", deposit.invoice.id, amount ]
    end
    backs = deposits.select { _1.over_applied.positive? }.map { [ "take_back", _1.invoice.id, _1.over_applied ] }
    (applied + backs).each_with_index.map do |(kind, source, amount), index|
      { kind:, source_invoice_id: source, source_line_item_id: nil, amount_cents: amount, tax_rates: [], tax_charged: [], position: position + index }
    end
  end

  # --- Taking a deposit and taking one back --------------------------------------------------

  # "30" or "30%" of the quote's total, or dollars ("300", "1,250.00"), as cents.
  def self.amount_cents(quote, kind, value)
    text = value.to_s.strip
    if kind == "percent"
      text = text.delete_suffix("%").strip
      percent = text.match?(/\A\d{1,3}(\.\d{1,2})?\z/) ? text.to_d : nil
      raise Refused, "Take from 1% to 100% of the quote's total, like 30." unless percent&.between?(1, 100) && percent.positive?

      (quote.totals.total.cents * percent / 100).round(0, BigDecimal::ROUND_HALF_UP).to_i
    else
      raise Refused, "Type the deposit in dollars and cents, like 300.00." unless text.match?(BillingCredits::AMOUNT)

      (text.delete("$,").to_d * 100).round.to_i
    end
  end

  def self.limit_message(quote, room)
    return "Nothing is left to take a deposit for on #{quote.number}: its deposits already cover what's still expected." unless room.positive?

    "A deposit on #{quote.number} can be at most #{Money.new(room, quote.currency).format}: what's still expected, less deposits not yet applied."
  end

  # Take a deposit: a draft deposit invoice for the quote, held to the cap under the quote's lock.
  def self.take!(quote, kind:, value:, by: nil)
    Invoice.transaction do
      QuoteWork.lock!(quote.id)
      quote.reload
      raise Refused, "Only an approved quote can take a deposit." unless quote.approved?

      cents = amount_cents(quote, kind, value)
      raise Refused, "A deposit can't be $0.00." unless cents.positive?

      room = new(quote).room_cents
      raise Refused, limit_message(quote, room) if cents > room

      invoice = Invoice.new(kind: "deposit", client: quote.client, property: quote.property, quote:, created_by: by, currency: quote.currency,
                            title: "Deposit for #{quote.title || quote.number}", tax_rates: [], prices_include_tax: false)
      item = invoice.line_items.build(key: SecureRandom.uuid, position: 0, name: "Deposit for #{quote.number}", quantity: 1, taxable: false)
      item.unit_price_cents = cents
      invoice.save!
      invoice.record!(:created, by:, from: "quote", number: quote.number)
      invoice
    end
  end

  # Take back: with no work invoice left to come, a take-back invoice for each deposit a refund
  # left over-applied (one untaxed line, "Deposit refunded on INV-0003"). Returns them.
  def self.take_back!(quote, by: nil)
    Invoice.transaction do
      QuoteWork.lock!(quote.id)
      quote.reload
      ledger = new(quote)
      over = ledger.deposits.select { _1.over_applied.positive? }
      raise Refused, "No deposit on #{quote.number} is over-applied." if over.empty?
      raise Refused, "#{quote.number} still has work to bill: its next invoice takes the refund back." if ledger.work_to_come?

      over.map do |deposit|
        invoice = Invoice.new(kind: "take_back", deposit_invoice: deposit.invoice, client: quote.client, property: quote.property, quote:, created_by: by,
                              currency: quote.currency, title: "Deposit refunded on #{deposit.invoice.number}", tax_rates: [], prices_include_tax: false)
        item = invoice.line_items.build(key: SecureRandom.uuid, position: 0, name: "Deposit refunded on #{deposit.invoice.number}", quantity: 1, taxable: false)
        item.unit_price_cents = deposit.over_applied
        invoice.save!
        invoice.record!(:created, by:, from: "quote", number: quote.number)
        invoice
      end
    end
  end

  # A work invoice is still to come: work left to bill, or a work invoice not sent yet.
  def work_to_come? = progress.forward_invoice.present? || progress.unsent_work_drafts.any?

  # Work under way (PAY-07: billing before it becomes Take a deposit): a job started or done, or
  # something billed for the work that went out.
  def work_under_way? = quote.jobs.any? { _1.status.in?(%w[in_progress completed]) } || progress.sent_invoices.any?

  def progress = @progress ||= QuoteProgress.new(quote)

  # Take back is offered: something over-applied and no work invoice left to take it.
  def take_back? = summary.over_applied.positive? && !work_to_come?
end
