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
#   owed         what the deposit invoice still asks for, its balance (Invoice#covered_cents):
#                amount − paid − refunded after applying − released, never below zero. Refunded
#                after applying is money that came off work invoices and was then refunded or
#                lost (DepositInvoice#deposit_settlement): take-backs bring it back, so it's never
#                also owed again on the deposit, and paying the balance always lowers it.
#                Released: what it no longer asks for (Stop asking, or a void after the refund).
#
# The cap: a new deposit is at most QTE-09's still expected (`QuoteProgress#still_expected_cents`,
# before deposits) less deposits not yet applied (what each asks for, paid or not, less what's
# been applied of it). JOB-10: for a recurring quote, still expected is its series'
# (`SeriesProgress#totals`: the occurrences still to be paid for), or with no end the first visit's
# price (owner, 2026-12-02); percent is of one visit; and
# each visit's invoice takes deposits oldest first like any work invoice for the quote.
#
# Read under PAY-06's lock (the quote's) wherever it decides money: taking a deposit, a take-back,
# a work invoice's credits at each save and at send, a payment.
#
# #645 (owner, D1): a job without a quote takes deposits the same way (JobDeposits): `for` picks.
class QuoteDeposits
  class Refused < StandardError; end

  # applied: net of take-backs; gross: its deposit credits alone (what settles the deposit).
  Deposit = Data.define(:invoice, :amount, :paid, :applied, :gross) do
    def left = invoice.sent_at ? [ paid - applied, 0 ].max : 0
    def over_applied = [ applied - paid, 0 ].max
    def owed = invoice.sent_at ? invoice.balance.cents : amount
    # What the cap still counts: what's still to be paid of it, and what's paid and not yet applied.
    def unapplied = owed + left
    # Take-backs (credits and take-back invoices) for it: refunded after it came off, billed back.
    def taken_back = gross - applied
  end

  # Cents. asked: what the sent deposits ask for; paid, applied, left, over_applied and owed, summed
  # (deposit by deposit); taken_off (credits alone) and taken_back (take-backs), applied's two parts,
  # shown apart so neither reads negative; unused: left once the quote is closed (or it's a series)
  # with nothing left to charge; spare: until then, what's left past what the work still to come can take.
  Summary = Data.define(:count, :asked, :paid, :applied, :taken_off, :taken_back, :left, :over_applied, :owed, :unused, :spare) do
    def any? = count.positive?
    def to_come_off = left - spare - unused
  end

  attr_reader :quote

  # except: the invoice being worked out or checked (its own credits and amount aren't counted).
  # progress: the page's QuoteProgress, when it has one already (never under a lock: it's read fresh).
  # series_progress: the same for a recurring quote's SeriesProgress.
  # A quote's deposits, or a job's without a quote (#645).
  def self.for(source, **) = source.is_a?(Job) ? JobDeposits.new(source, **) : new(source, **)

  def initialize(quote, except: nil, progress: nil, series_progress: nil)
    @quote = quote
    @except_id = except&.id
    @progress = progress
    @series_progress = series_progress
  end

  # The quote's deposits that aren't void, drafts too (they hold room under the cap), oldest first.
  def deposits
    @deposits ||= begin
      invoices = deposit_invoices.where.not(status: "void").where.not(id: @except_id).order(:id).to_a
      ids = invoices.map(&:id)
      credits = InvoiceCredit.counted.where(source_invoice_id: ids, kind: InvoiceCredit::AFTER_TAX).where.not(invoice_id: @except_id)
                             .group(:source_invoice_id, :kind).sum(:amount_cents)
      # A take-back invoice not yet sent holds what it takes back, so a work draft doesn't take it too.
      take_backs = Invoice.where(deposit_invoice_id: ids, kind: "take_back").where.not(status: "void").where.not(id: @except_id).group(:deposit_invoice_id).sum(:total_cents)
      invoices.map do |invoice|
        gross = credits.fetch([ invoice.id, "deposit" ], 0)
        applied = gross - credits.fetch([ invoice.id, "take_back" ], 0) - take_backs.fetch(invoice.id, 0)
        Deposit.new(invoice:, amount: invoice.total_cents.to_i, paid: invoice.sent_at ? invoice.amount_paid_cents.to_i : 0, applied:, gross:)
      end
    end
  end

  def any? = deposits.any?

  def deposit_invoices = Invoice.where(quote_id: quote.id, kind: "deposit")

  def summary
    @summary ||= begin
      sent = deposits.select { _1.invoice.sent_at }
      left = sent.sum(&:left)
      over_applied = sent.sum(&:over_applied)
      done = finished?(left)
      Summary.new(count: sent.size, asked: sent.sum(&:amount), paid: sent.sum(&:paid), applied: sent.sum(&:applied), taken_off: sent.sum(&:gross),
                  taken_back: sent.sum(&:taken_back), left:, over_applied:, owed: sent.sum(&:owed), unused: done ? left : 0,
                  spare: done ? 0 : spare_cents(left, over_applied))
    end
  end

  # Nothing more will come off the deposits: the quote closed (or it's a series) with nothing left to
  # charge. Completing the last job closes a quote before its work is billed, so until that invoice is
  # sent, what's left still comes off it, unless it comes to $0 (#771). Even at $0 it can still take back
  # a refunded deposit, and another deposit pays for that.
  def finished?(left)
    return false unless left.positive?

    quote.recurring? ? !work_to_come? : quote.closed? && progress.forward_cents.zero? && !(deposits.any? { _1.over_applied.positive? } && work_to_come?)
  end

  # What's left that the work still to come won't use, as things stand (owner, 2026-12-26): said before
  # the last invoice, not after it. Invoices take deposits up to what they charge plus what they take back.
  def spare_cents(left, over_applied)
    return 0 unless left.positive? && (coming = coming_cents)

    spare = (left - coming - over_applied).clamp(0, left)
    spare > rounding_cents ? spare : 0
  end

  # Several invoices still to come each round their tax as if they went out next, so together they can be
  # a cent per rate off what they'll charge in the end. That isn't money left over.
  def rounding_cents
    return 0 if quote.recurring?

    [ progress.unsent_work_drafts.size + (progress.forward_invoice ? 1 : 0) - 1, 0 ].max * quote.tax_rate_list.size
  end

  # What the invoices still to come charge, before deposits. Nil for a series with no end: there's always
  # another visit. (Not `still_expected_cents`: a quote's totals read this summary.)
  def coming_cents
    return progress.forward_cents unless quote.recurring?

    series_progress.totals.still_expected if quote.series.planned_count || quote.series.made_all?
  end

  # --- The cap ----------------------------------------------------------------------------

  # What the client is still expected to pay for the quote's work (QTE-09), before deposits; for a
  # recurring quote, its series' (JOB-10), or with no end one visit's price (owner, 2026-12-02).
  def still_expected_cents
    @still_expected_cents ||= if !quote.recurring? then progress.still_expected_cents
    elsif quote.series.planned_count.nil? then quote.totals.total.cents
    else series_progress.totals.still_expected
    end
  end

  # Deposits not yet applied: what each asks for, paid or not, less what's been applied of it.
  def unapplied_cents = deposits.sum(&:unapplied)

  # The most a new deposit can be.
  def room_cents = [ still_expected_cents - unapplied_cents, 0 ].max

  # --- Credits on a work invoice ----------------------------------------------------------

  # InvoiceCredit attributes for a work invoice whose total due before deposits is `cap` cents:
  # each over-applied deposit is taken back in full, and each deposit's left is applied, oldest
  # first, up to the cap plus those take-backs (so a take-back never sits beside a deposit left
  # unused, and the due never goes below zero). Listed deposits first, then take-backs. Positions
  # follow the pre-tax credits'.
  def credits_for(cap, position: 0)
    backs = deposits.select { _1.over_applied.positive? }.map { [ "take_back", _1.invoice.id, _1.over_applied ] }
    cap += backs.sum(&:last)
    applied = deposits.filter_map do |deposit|
      amount = [ deposit.left, cap ].min
      next unless amount.positive?

      cap -= amount
      [ "deposit", deposit.invoice.id, amount ]
    end
    (applied + backs).each_with_index.map do |(kind, source, amount), index|
      { kind:, source_invoice_id: source, source_line_item_id: nil, amount_cents: amount, tax_rates: [], tax_charged: [], position: position + index }
    end
  end

  # --- Taking a deposit and taking one back --------------------------------------------------

  # "30" or "30%" of the quote's total (one visit's, for a recurring quote; #645: a job's own), or
  # dollars ("300", "1,250.00"), as cents.
  def self.amount_cents(quote, kind, value)
    text = value.to_s.strip
    if kind == "percent"
      text = text.delete_suffix("%").strip
      percent = text.match?(/\A\d{1,3}(\.\d{1,2})?\z/) ? text.to_d : nil
      raise Refused, "Take from 1% to 100% of #{whole_label(quote)}, like 30." unless percent&.between?(1, 100) && percent.positive?

      (quote.totals.total.cents * percent / 100).round(0, BigDecimal::ROUND_HALF_UP).to_i
    else
      raise Refused, "Type the deposit in dollars and cents, like 300.00." unless text.match?(BillingCredits::AMOUNT)

      (text.delete("$,").to_d * 100).round.to_i
    end
  end

  def self.whole_label(source) = source.is_a?(Job) ? "the job's total" : (source.recurring? ? "one visit" : "the quote's total")

  def self.limit_message(quote, room)
    return "Nothing is left to take a deposit for on #{quote.number}: its deposits already cover what's still expected." unless room.positive?

    "A deposit on #{quote.number} can be at most #{Money.new(room, quote.currency).format}: what's still expected, minus deposits not yet taken off an invoice."
  end

  # Take a deposit: a draft deposit invoice for the quote (#645: or a job without one), held to the
  # cap under PAY-06's lock.
  def self.take!(quote, kind:, value:, by: nil)
    job = quote if quote.is_a?(Job)
    Invoice.transaction do
      job ? WorkBilling.lock!(jobs: [ job ]) : QuoteWork.lock!(quote.id)
      quote.reload
      refuse_take!(quote)

      cents = amount_cents(quote, kind, value)
      raise Refused, "A deposit can't be $0.00." unless cents.positive?

      room = self.for(quote).room_cents
      raise Refused, limit_message(quote, room) if cents > room

      invoice = Invoice.new(kind: "deposit", client: quote.client, property: quote.property, quote: (quote unless job), job:, created_by: by, currency: quote.currency,
                            title: "Deposit for #{quote.title || quote.number}", tax_rates: [], prices_include_tax: false).due_on_receipt! # #645
      item = invoice.line_items.build(key: SecureRandom.uuid, position: 0, name: "Deposit for #{quote.number}", quantity: 1, taxable: false)
      item.unit_price_cents = cents
      invoice.save!
      invoice.record!(:created, by:, from: job ? "job" : "quote", number: quote.number)
      invoice
    end
  end

  def self.refuse_take!(source)
    unless source.is_a?(Job)
      raise Refused, "Only an approved quote can take a deposit." unless source.approved?
      return
    end
    raise Refused, "#{source.number} is from quote #{source.quote.number}: take the deposit on the quote." if source.quote
    raise Refused, "#{source.number} is #{source.status_label.downcase}: a deposit is for work still to do." unless source.open?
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

  # A work invoice is still to come: work left to bill, or a work invoice not sent yet (`besides`:
  # but that one). For a series: visits still to be made, or still expected on those made.
  def work_to_come?(besides: nil)
    if quote.recurring?
      return true if !quote.series.made_all? || (series_progress.draft_ids - [ besides&.id ]).any?

      draft = besides && series_progress.draft_ids.include?(besides.id) ? besides.totals.charged.cents : 0
      series_progress.totals.still_expected - draft > 0
    else
      progress.forward_invoice.present? || (progress.unsent_work_drafts.map(&:id) - [ besides&.id ]).any?
    end
  end

  # Work under way (PAY-07: billing before it becomes Take a deposit): a job started or done, or
  # something billed for the work that went out.
  def work_under_way? = quote.jobs.any? { _1.status.in?(%w[in_progress completed]) } || progress.sent_invoices.any?

  def progress = @progress ||= QuoteProgress.new(quote)
  def series_progress = @series_progress ||= SeriesProgress.new(quote.series)

  # Sent deposits still asking for money when `invoice` (a work draft) bills the last of the work:
  # once it goes out, nothing is left for them to come off, so staff are warned (never voided for them).
  def unpaid_when_last(invoice)
    return [] if work_to_come?(besides: invoice)

    deposits.select { _1.invoice.sent_at && _1.owed.positive? }
  end

  # Take back is offered: something over-applied and no work invoice left to take it.
  def take_back? = summary.over_applied.positive? && !work_to_come?

  # Stop asking for the rest is offered on a sent deposit that can't be voided (it has payments)
  # still asking for money, once nothing is left for it to come off: no work left to bill, and no
  # work draft but `invoice` (the one billing the last of the work, when it's shown there).
  def releasable?(deposit, invoice: nil)
    deposit.invoice.sent_at && !deposit.invoice.voidable? && deposit.owed.positive? && !work_to_come?(besides: invoice)
  end
end
