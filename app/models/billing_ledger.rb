# PAY-08: what's been billed of a quote's work (or of a job without a quote), read once under
# PAY-06's lock: final bills, progress billed before the work was done, and what's been credited.
# Progress and credits are what the progress invoice charged for a line, net of its discounts
# (the quote's percent, any typed on it) and before tax: discounts on a progress invoice apply
# to the cash collected on it, and a final bill deducts only that net amount (owner, 2026-11-23).
# What's left of a line to bill is measured in line subtotals (before an invoice's discount).
#
# - Progress on a job line is credited on that line's final bill; progress on a quote line, or on
#   the line of a job later cancelled, on its quote line's final bills (its "home").
# - Over-billed: progress not yet credited on a home with nothing left to bill (no to-do quantity
#   and every claim billed or cancelled; QTE-09's Not going ahead isn't to do, so it counts).
# - Only what's on invoices that went out is credited, and only credits on invoices that went out
#   count as used; a draft's are worked out again when it's sent.
# - The quote's discount is applied as staff choose on each invoice (owner, 2026-11-23):
#   outstanding_cents, work_left_cents and uncredited_cents give the range BillingCredits holds
#   the choice to. A line's fixed discount stays shared by quantity billed (line_share_cents).
#
#   ledger = BillingLedger.new(quote:, except: invoice)
#   ledger.over_billed_cents, ledger.left_cents(job_line), ledger.outstanding_cents
class BillingLedger
  attr_reader :quote, :jobs, :progress, :finals

  # forecast (QTE-09): reading for an invoice that bills all the work left, as if it were all done
  # (QuoteProgress#forward_invoice): the discount scales for a shortfall or work not going ahead.
  def initialize(quote: nil, job: nil, except: nil, current: [], forecast: false)
    @quote = quote
    @forecast = forecast
    @current = current # the excepted invoice's lines: its direct bills are work done, for a shortfall
    @jobs = quote ? quote.jobs.to_a : [ job ]
    @except_id = except&.id
    @quote_lines = (quote ? quote.line_items.to_a : []).index_by(&:id)
    @jobs_by_id = @jobs.index_by(&:id)
    @job_lines = JobLineItem.where(job_id: @jobs_by_id.keys).includes(:claim).order(:id).to_a.index_by(&:id)
    bills = InvoiceLineItem.where.not(invoice_status: "void").includes(invoice: %i[line_items revisions credits]) # what each charged, without a query per invoice
                           .where("invoice_line_items.job_line_item_id IN (:jobs) OR invoice_line_items.quote_line_item_id IN (:quotes)",
                                  jobs: @job_lines.keys.presence || [ 0 ], quotes: @quote_lines.keys.presence || [ 0 ])
    bills = bills.where.not(invoice_id: @except_id) if @except_id
    @finals, @progress = bills.order(:id).to_a.partition(&:final)
    # In the order they went out, drafts last (a fixed key: never the clock, which would follow the
    # order rows happen to come back in).
    @progress.sort_by! { [ _1.invoice.sent_at ? 0 : 1, _1.invoice.sent_at || Time.at(0), _1.invoice_id, _1.position, _1.id ] }
    # QTE-10: claims whose work keeps a price a change order replaced (KeptPrices), read up front.
    @kept_claims = quote ? JobClaim.where(quote_line_item_id: @quote_lines.keys).where.not(kept_unit_price_cents: nil).includes(:job, :job_line_item, :invoice_line_item).to_a : []
    @used = used_credits.where(source_line_item_id: @progress.map(&:id))
                         .group(:source_line_item_id).sum(:amount_cents)
  end

  def quote_line(id) = @quote_lines[id]

  # #642: a line above the quote that the client hasn't approved is never billed
  # (QuoteChangeOrder.held_job_line_ids): like a cancelled job's lines, it's no work left to bill.
  def held?(job_line) = (@held_ids ||= QuoteChangeOrder.held_job_line_ids(@job_lines.keys)).include?(job_line.id)
  def dead?(job_line) = @jobs_by_id[job_line.job_id].status == "cancelled" || held?(job_line)
  def job_line(id) = @job_lines[id]

  # { line key => net charged } as the client has the invoice (QTE-09): its sent version while revised.
  def charged_keys(invoice) = charged(invoice)

  # Done: nothing to do and every live job on it completed (progress billing is for work not done).
  def done?(line) = line.to_do_quantity <= 0 && live_job_lines(line).all? { @jobs_by_id[_1.job_id].status == "completed" }

  # JOB-10: each occurrence of a recurring quote is billed on its own, so its invoice reads its job's
  # billing alone (its tax isn't rounded on the series' running total, PAY-08's prior).
  def self.for(invoice)
    quote = invoice.quote unless invoice.quote&.recurring? && invoice.job
    new(quote:, job: (invoice.job unless quote), except: invoice, current: invoice.current_line_items, forecast: invoice.forecast?)
  end

  # A line's subtotal in cents: quantity × price, less its own discount and share.
  def self.subtotal_cents(line, currency = line.document_currency) = Pricing::DocumentTotals.new(currency:, lines: [ line.to_pricing([]) ]).lines.first.subtotal.cents

  # --- Progress and credits ---------------------------------------------------------------

  # What its invoice charged for a progress line, net of that invoice's discounts, before tax.
  # While it's being revised, what the version the client was sent charged (owner, 2026-11-23:
  # credits follow the money charged, never an unsent change).
  def amount_cents(progress_line) = charged(progress_line.invoice).fetch(progress_line.key, 0)

  # The tax rates a progress line was charged at, which its credits use.
  def rates_of(progress_line)
    return [] unless progress_line.taxable

    progress_line.own_tax_rate_list || progress_line.invoice.tax_rate_list
  end

  # Progress that went out, less what's been credited of it.
  def remaining_cents(progress_line)
    return 0 unless progress_line.invoice.sent_at

    [ amount_cents(progress_line) - @used.fetch(progress_line.id, 0) - refunded_of(progress_line).first, 0 ].max
  end

  # Where a line's progress is credited: [:job, job line id] or [:quote, quote line id].
  def home(line)
    job_line = @job_lines[line.job_line_item_id]
    if job_line && !dead?(job_line) then [ :job, job_line.id ]
    elsif line.quote_line_item_id then [ :quote, line.quote_line_item_id ]
    elsif line.job_line_item_id then [ :job, line.job_line_item_id ]
    end
  end

  def pool(home) = (@pools ||= @progress.group_by { home(_1) })[home].to_a

  # Nothing left to bill: a job line with a final bill that went out (or on a cancelled job); a
  # quote line with nothing to do whose live claims are all billed so, direct bills included.
  # `billed` adds this invoice's final bills. (A draft's final bill is still to come: it credits
  # the progress when it's sent.)
  def nothing_left?(home, billed: [])
    kind, id = home
    billed_ids = sent_finals.filter_map(&:job_line_item_id).to_set + billed.filter_map(&:job_line_item_id)
    if kind == :job
      job_line = @job_lines[id]
      return job_line.nil? || billed_ids.include?(id) || dead?(job_line)
    end
    line = @quote_lines[id] or return true
    line.to_do_quantity <= 0 && live_job_lines(line).all? { billed_ids.include?(_1.id) } &&
      @finals.select { _1.quote_line_item_id == id && _1.job_line_item_id.nil? }.all? { _1.invoice.sent_at }
  end

  def over_billed_cents(billed: []) = over_billed(billed:).sum { remaining_cents(_1) }

  # Progress lines whose home has nothing left to bill, with something not yet credited.
  def over_billed(billed: [])
    @progress.select { remaining_cents(_1).positive? && (home = home(_1)) && nothing_left?(home, billed:) }
  end

  # Credits for an invoice's final bills: [[line, cap_cents]] in order, each cap what this bill
  # takes for the line after its discount share. Each line takes min(progress not yet credited,
  # what's left of its cap): its job line's own first, then its quote line's. Then over-billing,
  # up to what's left of the invoice. `bases` ({ tax rate => cents }) is what each rate is charged
  # on: a credit never takes one below zero, so tax and the total stay at zero or more; what it
  # can't take stays over-billed for the next invoice. Returns attributes for InvoiceCredit.
  # A line's progress is credited only at the tax rates it was charged at (BillingCredits refuses
  # a bill whose line is taxed otherwise), so a credit always equals what was charged.
  # `taken` ({ line => cents }) gathers what each final bill's own progress credits take.
  def credits_for(lines_with_caps, others_cap: 0, bases: {}, taken: Hash.new(0))
    @tax_credited = taxes_credited.dup # what each progress invoice's credits have taken, per rate, so far
    @tax_carried = taxes_carried.dup # and the tax they carry
    left = Hash.new { |hash, line| hash[line] = remaining_cents(line) }
    bases = Hash.new(0).merge(bases)
    credits = []
    take = lambda do |kind, progress, cap|
      rates = rates_of(progress)
      amount = [ left[progress], cap, *rates.map { bases[_1] } ].min
      next 0 unless amount.positive?

      credits << credit(kind, progress, amount)
      left[progress] -= amount
      rates.each { bases[_1] -= amount }
      amount
    end
    lines_with_caps.each do |line, cap, rates|
      pools_of(line).each do |progress|
        next unless rates.nil? || rates_of(progress).to_set == rates.to_set

        amount = take.(:progress, progress, cap)
        cap -= amount
        taken[line] += amount
      end
      others_cap += cap
    end
    over_billed(billed: lines_with_caps.map(&:first)).each { others_cap -= take.(:over_billed, _1, others_cap) }
    credits.each_with_index.map { |attributes, position| attributes.merge(position:) }
  end

  # The progress a final bill would credit: its job line's, then its quote line's.
  def pools_of(line) = [ home(line), ([ :quote, line.quote_line_item_id ] if line.quote_line_item_id) ].compact.uniq.flat_map { pool(_1) }

  # --- What's left to bill as progress ----------------------------------------------------

  # What's left of a line to bill as progress, net: what the final would charge for the rest of it
  # after the discount it will apply (the quote's percent or its expected share of a fixed one, a
  # lone job's own), less progress held on it. A progress invoice never charges a line more than
  # the final would (owner, 2026-11-23): with $100 off $1,000, at most $900 goes up front. A job
  # line has nothing left once it has a final bill, and never more than its quote line.
  def left_cents(line)
    case line
    when JobLineItem
      job = @jobs_by_id[line.job_id]
      return 0 if billed_job_line_ids.include?(line.id) || job.nil? || dead?(line)

      quote_line = @quote_lines[line.claim&.quote_line_item_id]
      own = after_discounts(subtotal(line) - expected_line_share(line, quote_line), job) - held(@progress.select { _1.job_line_item_id == line.id }) -
            (quote_line ? discount_left_part(quote_line, line.quantity.to_d / [ quote_line.quantity.to_d, 1 ].max) : 0)
      [ own, (left_cents(quote_line) if quote_line) ].compact.min.clamp(0..)
    when QuoteLineItem
      billed = @finals.select { _1.quote_line_item_id == line.id }.sum { subtotal(_1) }
      # QTE-09: work marked not going ahead is never billed, so progress can't take it either.
      (after_discounts(kept_value_cents(line) - quantity_value(line, line.not_going_ahead_quantity) - billed) -
        held(@progress.select { _1.quote_line_item_id == line.id }) - discount_left_part(line)).clamp(0..)
    end
  end

  # A quote line's part of the quote's discount still to come (its share of D, as the quote spreads
  # it, scaled by what's outstanding): progress leaves it for the final (owner, 2026-11-23).
  def discount_left_part(line, fraction = 1)
    total = quote_discount_cents
    return 0 unless total.positive?

    round(line_parts.fetch(line.id, 0) * fraction * (@outstanding ||= outstanding_cents) / total.to_d)
  end

  # Cents split by weight, each part rounded down, the cents left going to the largest remainders
  # (ties in order), so the parts add up exactly: { key => weight } to { key => cents }.
  def self.largest_remainder(cents, weights)
    total = weights.values.sum
    return weights.transform_values { 0 } unless total.positive?

    exact = weights.transform_values { cents * _1.to_d / total }
    parts = exact.transform_values(&:floor)
    (cents - parts.values.sum).times.zip(exact.sort_by.with_index { |(_, value), i| [ -(value - value.floor), i ] }) { |_, (key, _)| parts[key] += 1 }
    parts
  end

  # Tax rates as a key: the same rates in any order are one group.
  def self.group(rates) = rates.sort_by { [ _1.name, _1.percent ] }

  # The quote's discount by what its lines carry, taxed or not: { group => cents }, in the same
  # proportions as the quote spreads it (scaled for a shortfall), so invoices' tax adds up to the
  # quote's where the work is taxed as quoted (owner, 2026-11-23).
  def discount_mix
    @discount_mix ||= Hash.new(0).merge(scaled_mix)
  end

  # The full mix ({ group => cents } as the quote spreads D), scaled for a shortfall: D' spread by
  # largest remainder, no group above its full part (a group done in full keeps all of its part).
  def scaled_mix
    return {} unless quote_discount_cents.positive?

    full = line_parts.each_with_object(Hash.new(0)) { |(id, cents), mix| mix[group_of(@quote_lines[id])] += cents }
    weights = line_parts.each_with_object(Hash.new(0)) { |(id, cents), mix| mix[group_of(@quote_lines[id])] += cents * done_fraction(@quote_lines[id]) }
    parts = self.class.largest_remainder(quote_discount_cents, weights.transform_values { [ _1, 0 ].max })
    over = parts.sum { |group, cents| [ cents - full[group], 0 ].max }
    return parts unless over.positive?

    parts = parts.to_h { |group, cents| [ group, [ cents, full[group] ].min ] }
    room = parts.to_h { |group, cents| [ group, full[group] - cents ] }.select { _2.positive? }
    self.class.largest_remainder(over, room).each { |group, cents| parts[group] += cents }
    parts
  end

  # What a line carries of the quote's discount, taxed or not: the quote's tax rates or none. A job
  # taxed otherwise still counts as the quote's: its discount comes off those lines, at their
  # rates (owner, 2026-11-23).
  def group_of(line) = line&.taxable ? self.class.group(quote.tax_rate_list) : []

  # A progress line's group, by its id (for a credit).
  def progress_group(id) = group_of(@progress.find { _1.id == id })

  # A job line's expected part of its quote line's fixed discount d: d × its quantity ÷ the line's.
  def expected_line_share(job_line, quote_line) = shares? ? self.class.expected_line_share(job_line.quantity, quote_line) : 0

  # The same for a quantity of a quote line (a job's Value uses it too, #507).
  def self.expected_line_share(quantity, quote_line)
    return 0 unless quote_line&.discount_kind == "amount" && quote_line.quantity.to_d.positive?

    [ (quote_line.discount_amount_cents.to_i * quantity.to_d / quote_line.quantity.to_d).round(0, Money::ROUNDING).to_i, quote_line.discount_amount_cents.to_i ].min
  end

  # The live jobs doing a quote line, whose rates its final bills will be taxed at.
  def live_jobs_of(line) = live_job_lines(line).map { @jobs_by_id[_1.job_id] }.uniq

  # The invoices holding a line's final bills (drafts too), which leave nothing to bill as progress.
  def final_invoices(work)
    key = work.is_a?(JobLineItem) ? :job_line_item_id : :quote_line_item_id
    @finals.select { _1.public_send(key) == work.id }.map(&:invoice).uniq
  end

  # Line subtotal cents after the document discount the final will apply: a lone job's own. A
  # quote's discount is chosen per invoice (owner, 2026-11-23); what's still to come is held back
  # from progress as a whole (BillingCredits' minimum), not line by line.
  def after_discounts(cents, job = nil)
    return cents if quote || !cents.positive?

    case job&.discount_kind
    when "percent" then round(cents * (100 - job.discount_percent.to_d) / 100)
    when "amount" then lone_job_share(cents, job)
    else cents
    end
  end

  # --- The quote's discount, chosen per invoice (owner, 2026-11-23) ------------------------

  # D: the quote's discount in dollars, after line discounts, as the quote shows it (a percent
  # becomes its amount). None for a recurring quote (JOB-10) or a job without a quote. Once its work
  # is all done with less than quoted (a shortfall), it scales to the quoted value done: D × that
  # ÷ the quote's value, rounded once (owner, 2026-11-23), and `discount_mix` spreads it by largest
  # remainder; the rest is `unused_discount_cents`.
  def quote_discount_cents
    @quote_discount_cents ||= if all_done? && full_quote_discount_cents.positive?
      values = quote.current_line_items.zip(kept_totals.lines).map { |item, result| [ result.subtotal.cents, done_fraction(item) ] }
      whole = values.sum(&:first)
      whole.positive? ? round(full_quote_discount_cents * values.sum { _1 * _2 } / whole.to_d) : 0
    else
      full_quote_discount_cents
    end
  end

  def full_quote_discount_cents
    return 0 unless shares? && quote.discount_kind.in?(%w[amount percent])

    @full_quote_discount_cents ||= kept_totals.discount.cents
  end

  # QTE-10: the quote on PAY-08's base: completed or billed work at the price it was kept at, the
  # rest at the current price (KeptPrices). The quote's own totals until a change order changes a
  # price.
  def kept_totals = @kept_totals ||= kept_prices.totals
  def kept_prices = @kept_prices ||= KeptPrices.new(quote, claims: @kept_claims)

  # The quote's discount a shortfall leaves unused: shown as "not used", never outstanding.
  def unused_discount_cents = full_quote_discount_cents - quote_discount_cents

  # A shortfall is final once the quote's work is all done: nothing to do, and every job on it
  # completed or cancelled (what's left is billed, or nothing is).
  def all_done?
    return @all_done if defined?(@all_done)

    @all_done = quote.present? && (@forecast || (@quote_lines.values.none? { _1.to_do_quantity.positive? } && @jobs.all? { _1.status.in?(%w[completed cancelled]) }))
  end

  # How much of a quote line's value was done (billed, or completed to bill), at most all of it: 1
  # till the work is all done. By quantity, unless a change order left the line with work at two
  # prices (#760): then each part counts at the price it kept.
  def done_fraction(line)
    return 1 unless all_done? && line && line.quantity.to_d.positive?

    direct = (@finals + @current.select(&:final)).select { _1.quote_line_item_id == line.id && _1.job_line_item_id.nil? }
    jobs = live_job_lines(line)
    done = jobs.sum { _1.quantity.to_d } + direct.sum { _1.quantity.to_d }
    fraction = (done / line.quantity.to_d).clamp(0, 1)
    return fraction if fraction.zero? || fraction == 1

    kept = @kept_claims.select { _1.quote_line_item_id == line.id && kept_prices.kept_claim?(_1) }
    return fraction if kept.empty?

    # [quantity, price each after the line's percent]; what isn't kept is at the line's own price.
    own = net_price(line.unit_price_cents, (line.discount_percent if line.discount_kind == "percent"))
    whole = kept.map { [ _1.quantity.to_d, net_price(_1.kept_unit_price_cents, _1.kept_discount_percent) ] }
    whole << [ [ line.quantity.to_d - whole.sum(&:first), 0 ].max, own ]
    did = kept.map do |claim|
      # What was done: a job line's quantity, or what a direct bill charges (it can be revised lower).
      quantity = claim.job_line_item_id ? jobs.find { _1.id == claim.job_line_item_id }&.quantity.to_d : claim.invoice_line_item&.quantity.to_d
      [ [ quantity, claim.quantity.to_d ].min, net_price(claim.kept_unit_price_cents, claim.kept_discount_percent) ]
    end
    did << [ [ done - did.sum(&:first), 0 ].max, own ]
    fixed = line.discount_kind == "amount" ? line.discount_amount_cents.to_i : 0 # shared by quantity
    value = whole.sum { _1 * _2 } - fixed
    value.positive? ? ((did.sum { _1 * _2 } - fixed * fraction) / value).clamp(0, 1) : fraction
  end

  # What's left of it: D less what work invoices that aren't void apply (drafts hold theirs). What
  # a progress invoice applies only lowers the cash it collects: its final bill credits the net it
  # charged, so the work's invoices still give the whole discount (owner, 2026-11-23).
  def outstanding_cents = [ net_outstanding_cents, 0 ].max

  # The same, unclamped: below zero once a shortfall scaled the discount under what was applied
  # (the last invoice charges that back). What a last invoice couldn't take is owed: given.
  def net_outstanding_cents = quote_discount_cents - earlier_parts.sum { _1["cents"].to_i }

  # What other work invoices applied, by group and by the rates it came off: { group => { rates => cents } }.
  def applied_by_group
    earlier_parts.reject { _1["owed"] }.each_with_object(Hash.new { |hash, key| hash[key] = Hash.new(0) }) do |part, sums|
      sums[self.class.group(self.class.rates_from(part["from"] || part["rates"]))][self.class.group(self.class.rates_from(part["rates"]))] += part["cents"].to_i
    end
  end

  # What's left of the discount by tax group: the quote's mix less what other work invoices that
  # aren't void counted against each group (a part's `from`).
  def outstanding_by_group = fit_outstanding(net_outstanding_by_group.transform_values { [ _1, 0 ].max })

  # Unclamped: a group below zero took more than its scaled part.
  def net_outstanding_by_group
    left = Hash.new(0).merge(discount_mix)
    earlier_parts.each { |part| left[self.class.group(self.class.rates_from(part["from"] || part["rates"]))] -= part["cents"].to_i }
    left
  end

  # What a last invoice couldn't take of the scaled discount: a credit owed to the client, tracked
  # as over-billed (owner, 2026-11-24). With tax at its rates: what the client paid on it.
  def discount_owed_cents(with_tax: false, sent: false)
    parts = sent ? work_invoices.where.not(sent_at: nil).order(:id).pluck(:quote_discount_parts).flatten : earlier_parts
    self.class.discount_owed_cents(parts, with_tax:)
  end

  def self.discount_owed_cents(parts, with_tax: true)
    parts.compact.select { _1["owed"] }.sum do |part|
      cents = part["cents"].to_i
      with_tax ? cents + rates_from(part["rates"]).sum { (cents * _1.percent / 100).round(0, Money::ROUNDING).to_i } : cents
    end
  end

  # #759 (owner, 2026-12-21): what's left of the discount once no invoice is left to take it, with
  # the tax the client paid on it: the last of the work was dropped after it was billed with the
  # discount left for later. Worked out as things stand, never stored: put the work back, or bill
  # more, and it's outstanding again. A draft still to go out can take it, so it isn't owed yet.
  def discount_left_over_cents
    return 0 unless discount_settled? && outstanding_cents.positive?

    discount_with_tax(outstanding_by_group)
  end

  # The other way (owner, 2026-12-22): the invoices gave more of the discount than the work done
  # earned, and none is left to charge it back. The business is told, and bills for it if it wants.
  def discount_over_given_cents
    return 0 unless discount_settled? && net_outstanding_cents.negative?

    over = net_outstanding_by_group.transform_values { [ -_1, 0 ].max }
    discount_with_tax(self.class.largest_remainder(-net_outstanding_cents, over))
  end

  # A ledger as things would stand if what's still to do of this line weren't going ahead, or this
  # job were cancelled and its work with it: what the dialogs warn from. Nothing is saved.
  def self.if_dropped(quote, line: nil, job: nil)
    new(quote: Quote.find(quote.id)).tap { _1.send(:suppose_dropped, line:, job:) }
  end

  # Whether all a progress invoice charged is for work with nothing left to bill, none of it credited.
  def all_over_billed?(invoice)
    invoice.progress? && over_billed.select { _1.invoice_id == invoice.id }.sum { charged_with_tax(_1) - credited_with_tax(_1) } == invoice.total_cents
  end

  # Whether this invoice, voided and billed again, could take all the discount left: its work has the
  # room in each tax group, after what it took already and the progress it credits.
  def takes_discount_left?(invoice)
    room = Hash.new(0)
    @finals.select { _1.invoice_id == invoice.id && home_quote_line(_1) }.each { room[group_of(home_quote_line(_1))] += subtotal(_1) }
    Array(invoice.quote_discount_parts).reject { _1["owed"] }.each { room[self.class.group(self.class.rates_from(_1["from"] || _1["rates"]))] -= _1["cents"].to_i }
    InvoiceCredit.counted.where(invoice_id: invoice.id, source_line_item_id: @progress.map(&:id)).pluck(:source_line_item_id, :amount_cents).each { |id, cents| room[progress_group(id)] -= cents }
    outstanding_by_group.all? { |group, cents| cents <= room[group] }
  end

  # No invoice is left, or waiting as a draft, to settle the quote's discount.
  def discount_settled?
    shares? && !@forecast && all_done? && nothing_worth_billing? && !work_invoices.exists?(sent_at: nil)
  end

  # { group => cents } of the discount, with the tax the client paid (or didn't) on it.
  def discount_with_tax(by_group)
    by_group.select { _2.positive? }.sum do |group, cents|
      next cents if quote.prices_include_tax

      # At the rates the group's work was charged (a job can be taxed otherwise than its quote).
      billed = @finals.select { (home = home_quote_line(_1)) && group_of(home) == group }.group_by { self.class.group(_1.taxable ? _1.own_tax_rate_list || _1.invoice.tax_rate_list : []) }
      weights = billed.transform_values { |lines| [ lines.sum { subtotal(_1) }, 0 ].max }
      weights = { group => 1 } unless weights.values.sum.positive?
      cents + self.class.largest_remainder(cents, weights).sum { |rates, part| rates.sum { round(part * _1.percent.to_d / 100) } }
    end
  end

  def fit_outstanding(left)
    total = outstanding_cents
    return Hash.new(0).merge(left) if left.values.sum <= total
    return Hash.new(0) if total.zero?

    # A group took more than its part (a shortfall scaled it after): the rest shares what's left.
    Hash.new(0).merge(self.class.largest_remainder(total, left))
  end

  # B11: progress can't be billed once the work left, less progress not yet credited, can't take
  # the quote's discount left: any progress charge would leave too little.
  def progress_blocked? = quote.present? && outstanding_cents.positive? && work_left_cents - uncredited_cents - outstanding_cents <= 0

  # Whether progress has anything to bill: a line of the job (or the quote) with something left,
  # after progress already on invoices, drafts included.
  def progress_left?(job: nil)
    lines = job ? @job_lines.values.select { _1.job_id == job.id } : @quote_lines.values.reject { done?(_1) }
    lines.any? { left_cents(_1).positive? }
  end

  PROGRESS_BLOCKED = "Nothing is left to bill as progress: the work left is needed for the quote's discount."

  def self.rates_from(list) = Array(list).map { Pricing::TaxRate.new(name: _1["name"], percent: _1["percent"]) }

  # The quote's work still to bill after these final bills, after line discounts: lines on live
  # jobs without a final bill (added on site too) and what's still to do.
  def work_left_cents(billed: []) = work_left_by_group(billed:).values.sum

  # Whether billing these job lines (or, with none, the quote's to-do work directly) leaves no work
  # to bill: that invoice takes the whole of the quote's discount left.
  def finishes?(job_lines)
    ids = job_lines.map(&:id).to_set
    rest = @job_lines.values.reject { ids.include?(_1.id) || billed_job_line_ids.include?(_1.id) || dead?(_1) }
    rest.empty? && (job_lines.any? ? @quote_lines.values.none? { _1.to_do_quantity.positive? } : true)
  end

  # The same, by the tax it will carry: { rates => cents }.
  # A line on another invoice's draft is still to bill (B20): that draft works its share out again
  # when this one goes out, so this one isn't the last for its group.
  def work_left_by_group(billed: [])
    billed_ids = sent_finals.filter_map(&:job_line_item_id).to_set + billed.filter_map(&:job_line_item_id)
    left = Hash.new(0)
    @job_lines.values.select { !dead?(_1) && !billed_ids.include?(_1.id) }.each do |line|
      left[group_of(line)] += subtotal(line) - expected_line_share(line, @quote_lines[line.claim&.quote_line_item_id])
    end
    # A line billed directly on this invoice claims its work when it's saved: it isn't to do.
    direct = billed.select { _1.new_record? && _1.job_line_item_id.nil? && _1.quote_line_item_id }.group_by(&:quote_line_item_id)
    @quote_lines.each_value do |line|
      left[group_of(line)] += to_do_value(line, less: direct.fetch(line.id, []).sum { |item| item.quantity.to_d })
    end
    # What those drafts already hold of the discount isn't room for more.
    @finals.reject { _1.invoice.sent_at }.map(&:invoice).uniq.each do |draft|
      Array(draft.quote_discount_parts).reject { _1["owed"] }.each { left[self.class.group(self.class.rates_from(_1["from"]))] -= _1["cents"].to_i }
    end
    left
  end

  # Progress charged and not yet credited, on invoices that went out: what later final bills must
  # still take off. (A progress draft isn't charged yet: it's checked against what's left when
  # it's sent.)
  def uncredited_cents = @progress.sum { remaining_cents(_1) }

  # The same with the tax it carried, as the client was charged, less what was refunded as owed back.
  # { progress line id => cents }
  def uncredited_with_tax = @progress.select { _1.invoice.sent_at }.to_h { [ _1.id, [ charged_with_tax(_1) - credited_with_tax(_1) - refunded_of(_1).sum, 0 ].max ] }

  # The same, by group (taxed or not).
  def uncredited_by_group = @progress.each_with_object(Hash.new(0)) { |line, sums| sums[group_of(line)] += remaining_cents(line) }

  def to_do_value(line, less: 0) = quantity_value(line, line.to_do_quantity - less)

  # A quantity of a quote line at its current price, after its own discount in proportion.
  def quantity_value(line, quantity)
    quantity = quantity.to_d
    return 0 unless quantity.positive?

    gross = round(quantity * line.unit_price_cents.to_i)
    off = case line.discount_kind
    when "percent" then round(gross * line.discount_percent.to_d / 100)
    when "amount" then line.quantity.to_d.positive? ? round(line.discount_amount_cents.to_i * quantity / line.quantity.to_d) : 0
    else 0
    end
    [ gross - off, 0 ].max
  end

  # A job without a quote keeps its own fixed discount D: × (its subtotal − D) ÷ its subtotal.
  def lone_job_share(cents, job)
    base = job.line_items.sum { subtotal(_1) }
    base.positive? ? round(cents * [ base - job.discount_amount_cents.to_i, 0 ].max / base.to_d) : cents
  end

  # --- Discount shares ---------------------------------------------------------------------

  # A quote line's value after its discount: billed quantity at the price it was billed at,
  # completed at the job's, the rest at the current price (QTE-10).
  def kept_value_cents(line, current: [])
    billed = (@finals + current).select { _1.final && _1.quote_line_item_id == line.id }
    billed_ids = billed.filter_map(&:job_line_item_id)
    completed = live_job_lines(line).select { @jobs_by_id[_1.job_id].status == "completed" && !billed_ids.include?(_1.id) }
    rest = [ line.quantity.to_d - (billed + completed).sum { _1.quantity.to_d }, 0 ].max
    gross = (billed + completed).sum(&:line_amount_cents) + (rest * line.unit_price_cents.to_i).round(0, Money::ROUNDING).to_i
    off = case line.discount_kind
    when "percent" then (gross * line.discount_percent.to_d / 100).round(0, Money::ROUNDING).to_i
    when "amount" then line.discount_amount_cents.to_i
    else 0
    end
    (gross - off.clamp(0, gross)).clamp(0..)
  end

  # QTE-10: what's left of a quote line to bill if it were `probe` (the line with a change order's
  # quantity, price and discount): its value then, less work not going ahead, final bills and progress
  # held on it (the quote line's own and its jobs' lines'). Below zero, the change would leave it
  # billed for more than it's worth.
  def room_if(probe)
    line = @quote_lines.fetch(probe.id)
    billed = @finals.select { _1.quote_line_item_id == line.id }.sum { subtotal(_1) }
    held = held(@progress.select { _1.quote_line_item_id == line.id || @job_lines[_1.job_line_item_id]&.claim&.quote_line_item_id == line.id })
    kept_value_cents(probe) - quantity_value(probe, line.not_going_ahead_quantity) - billed - held
  end

  # QTE-10: what the quote's invoices have billed so far, net before tax: final bills less the
  # quote's discount they applied, and progress not yet credited. A change can't leave the quote
  # worth less than this.
  def billed_net_cents
    @finals.sum { subtotal(_1) } - (quote_discount_cents - net_outstanding_cents) + held(@progress)
  end

  # Progress billed on a job line, net, not yet credited (QTE-10's limit on a job line's new price).
  def held_on_job_line(job_line) = held(@progress.select { _1.job_line_item_id == job_line.id })

  # A quote line's fixed discount d over quantity q, for this invoice's bills of it:
  # min(d, round(d × quantity billed ÷ q)) less what earlier bills of it took.
  def line_share_cents(line, current)
    return 0 unless shares? && line.discount_kind == "amount" && line.quantity.to_d.positive?

    earlier = sent_finals.select { _1.quote_line_item_id == line.id }
    quantity = (earlier + current).sum { _1.quantity.to_d }
    target = [ line.discount_amount_cents.to_i, round(line.discount_amount_cents.to_i * quantity / line.quantity.to_d) ].min
    (target - earlier.sum(&:discount_share_cents)).clamp(0..)
  end

  # A quote line's percent discount, shared out the same way (B16, owner, 2026-11-24): each bill's
  # share is round(percent × gross billed so far on the line) less what earlier bills of it took,
  # so a line's bills add up to the discount on its whole quantity whichever way it's split (rounded
  # per job line, they could be a cent out). Returns one share per bill in `current`; a bill whose
  # job line carries another percent keeps its own discount and takes none.
  def percent_shares(line, current)
    return current.map { 0 } unless shares? && line.discount_kind == "percent"

    earlier = sent_finals.select { _1.quote_line_item_id == line.id && percent_bill?(line, _1) }
    gross = earlier.sum(&:line_amount_cents)
    given = earlier.sum(&:discount_share_cents)
    current.map do |item|
      next 0 unless percent_bill?(line, item)

      gross += item.line_amount_cents
      share = (round(gross * line.discount_percent.to_d / 100) - given).clamp(0..[ item.line_amount_cents, 0 ].max)
      given += share
      share
    end
  end

  # Whether a bill of this quote line takes the quote line's percent as a share: its job line
  # carries that percent (a direct bill copies it).
  def percent_bill?(line, item)
    return true unless item.job_line_item_id

    job_line = @job_lines[item.job_line_item_id]
    job_line.nil? || (job_line.discount_kind == "percent" && job_line.discount_percent.to_d == line.discount_percent.to_d)
  end

  # Recurring quotes don't share (JOB-10).
  def shares? = quote.present? && !quote.recurring?

  # --- Summaries for the quote and job pages ----------------------------------------------

  # { billed:, credited:, over_billed:, owed: } in cents with tax, as the client was charged, for
  # the quote, or only a job's own lines. Over-billing is credited on the next invoice while there's
  # work left to bill; once there's none, it's owed to the client, as is what a last invoice
  # couldn't take of a scaled discount (owner, 2026-11-24). Nothing credits that: OwedToClient says what to do.
  # With tax as charged (B14): a line's share of its invoice's tax at each rate (largest
  # remainder, so an invoice's lines add up to what it charged), and each credit's tax as stored.
  def summary(job: nil)
    lines = job ? @progress.select { (jl = @job_lines[_1.job_line_item_id]) && jl.job_id == job.id } : @progress
    sent = lines.select { _1.invoice.sent_at }
    over = (over_billed & lines).sum { charged_with_tax(_1) - credited_with_tax(_1) - refunded_of(_1).sum }
    owed = job ? 0 : discount_owed_cents(with_tax: true, sent: true)
    owed += discount_left_over_cents unless job
    over += tax_over_charged_cents unless job
    over, owed = 0, owed + over if nothing_left_to_bill?
    # PAY-09: refunds a person said were owed back. One on progress not credited yet is already off what
    # it charged (refunded_of), so off what's over; the rest comes off what's owed. More than that (given
    # as goodwill, or work back on since) is `over_refunded`: nothing takes it back by itself.
    given = lines.sum { refunded_of(_1).sum }
    rest = job ? 0 : refund_credits - @progress.sum { refunded_of(_1).sum }
    settled = [ rest, owed ].min
    owed -= settled
    refunded = given + settled
    { refunded:, over_refunded: rest - settled, billed: sent.sum { charged_with_tax(_1) }, credited: sent.sum { credited_with_tax(_1) }, over_billed: over, owed: }
  end

  # PAY-09: [cents before tax, tax] of a progress line given back as a refund that was owed back, so
  # its invoice charged that much less and a later one credits that much less. Its invoice's credit,
  # off what's not credited yet: of lines for work that isn't happening first, then of the rest.
  def refunded_of(line)
    @refunded_of ||= @progress.group_by(&:invoice).each_with_object({}) do |(invoice, lines), shares|
      next unless invoice.sent_at && !invoice.void? && invoice.refund_credit_cents.positive?

      left = lines.to_h { [ _1.id, [ amount_cents(_1) - @used.fetch(_1.id, 0), 0 ].max ] }
      room = lines.to_h { [ _1.id, left[_1.id].positive? ? [ charged_with_tax(_1) - credited_with_tax(_1), 0 ].max : 0 ] }
      credit = invoice.refund_credit_cents
      lines.partition { (home = home(_1)) && nothing_left?(home, billed: []) }.each do |some|
        of = room.slice(*some.map(&:id))
        off = [ credit, of.values.sum ].min
        next unless off.positive?

        credit -= off
        self.class.largest_remainder(off, of).each do |id, cents|
          cents = [ cents, room[id] ].min
          before_tax = cents == room[id] ? left[id] : [ round(left[id] * cents / room[id].to_d), cents ].min
          shares[id] = [ before_tax, cents - before_tax ]
        end
      end
    end
    @refunded_of.fetch(line.id, [ 0, 0 ])
  end

  # The credits for refunds on the quote's (or job's) work and progress invoices that went out.
  def refund_credits
    scope = Invoice.where(id: InvoiceJob.where(job_id: jobs.map(&:id)).select(:invoice_id))
    scope = scope.or(Invoice.where(quote_id: quote.id)) if quote
    scope.where(kind: %w[work progress]).where.not(status: "void").where.not(sent_at: nil).sum(:refund_credit_cents).to_i
  end

  # What a progress line charged, with its share of its invoice's tax: shared over every line on
  # that invoice at the rate, as the client has it (the sent version while revised), so a line
  # that isn't the work's (a custom line from before #504, a final bill) keeps its own tax.
  def charged_with_tax(line)
    return amount_cents(line) if line.invoice.prices_include_tax

    amount_cents(line) + charged_taxes(line.invoice).sum do |rate, tax|
      weights = taxed_at(line.invoice, rate)
      weights.key?(line.key) ? self.class.largest_remainder(tax, weights)[line.key] : 0
    end
  end

  # The credits that count as used: those on other invoices that went out. A forecast bills what the
  # drafts don't, so what they credit is used too (#772).
  def used_credits
    credits = InvoiceCredit.joins(:invoice).where.not(invoices: { status: "void" }).where.not(invoice_id: @except_id)
    @forecast ? credits : credits.where.not(invoices: { sent_at: nil })
  end

  # What's been credited of a progress line, with the tax each credit carries.
  def credited_with_tax(line) = @used.fetch(line.id, 0) + (line.invoice.prices_include_tax ? 0 : used_tax.fetch(line.id, 0))

  def used_tax
    @used_tax ||= used_credits.where(source_line_item_id: @progress.map(&:id))
                               .pluck(:source_line_item_id, :tax_charged).each_with_object(Hash.new(0)) { |(id, taxes), sums| sums[id] += taxes.sum { _1["cents"].to_i } }
  end

  # B19: tax charged past the true cumulative tax, per rate (a void took an invoice out of the base
  # after a later one had rounded up on it). An invoice's tax never goes below zero, so a later one
  # takes it back if it can; once nothing is left to bill it's owed to the client.
  def tax_over_charged_by_rate
    sums = Hash.new { |hash, rate| hash[rate] = [ 0, 0 ] }
    (@progress + @finals).map(&:invoice).uniq.select { _1.sent_at && !_1.prices_include_tax }.each do |invoice|
      invoice.charged_net_by_rate.each do |rate, (base, tax)|
        sums[rate][0] += base
        sums[rate][1] += tax
      end
    end
    sums.to_h { |rate, (base, tax)| [ rate, [ tax - round(base * rate.percent.to_d / 100), 0 ].max ] }.select { _2.positive? }
  end

  def tax_over_charged_cents = tax_over_charged_by_rate.values.sum

  # No work is left to bill, so no later invoice can credit anything: every live job line billed on
  # an invoice that went out, and nothing to do. (A draft credits what it can when it's sent, #756.)
  def nothing_left_to_bill? = finishes?([]) && @quote_lines.values.none? { _1.to_do_quantity.positive? } && @finals.all? { _1.invoice.sent_at }

  private

  def credit(kind, progress, amount)
    { kind: kind.to_s, source_invoice_id: progress.invoice_id, source_line_item_id: progress.id, amount_cents: amount,
      tax_rates: (progress.taxable ? progress.tax_rates || progress.invoice.tax_rates : []), tax_charged: credit_tax(progress, amount) }
  end

  # B14: the tax a credit carries at each rate, as its progress invoice charged it. That invoice's
  # tax at a rate, T on a base B (what its lines at that rate charged), goes to its credits in step
  # with what they've taken: round(T × after ÷ B) − round(T × before ÷ B). So once all of it is
  # credited, its credits carry exactly the T it charged, however they're split.
  def credit_tax(progress, amount)
    invoice = progress.invoice
    taxes = charged_taxes(invoice)
    rates_of(progress).filter_map do |rate|
      base = taxed_at(invoice, rate).values.sum # every line's, as the panel shares it (#504)
      tax = taxes.fetch(rate, 0)
      before = @tax_credited[[ invoice.id, rate ]]
      # What all its credits so far should carry, less what they do (B17), so its credits carry
      # exactly what it charged once it's all credited.
      cents = base.positive? ? (round(tax * (before + amount) / base.to_d) - @tax_carried[[ invoice.id, rate ]]).clamp(0..) : 0
      @tax_carried[[ invoice.id, rate ]] += cents
      @tax_credited[[ invoice.id, rate ]] += amount
      { "name" => rate.name, "percent" => rate.percent.to_d.to_s("F"), "cents" => cents }
    end
  end

  # { key => net charged } of every line an invoice charged at a rate, the work's or not (a custom
  # line from before #504, a final), as the client has it: the base its tax at that rate is shared
  # over, so the work's lines carry only their own tax.
  def taxed_at(invoice, rate)
    lines = (@charged_lines ||= {})[invoice.id] ||= invoice.charged_line_items
    (@taxed_at ||= {})[[ invoice.id, rate ]] ||= lines.select { rates_of(_1).include?(rate) }.to_h { [ _1.key, charged(invoice).fetch(_1.key, 0) ] }
  end

  # { rate => cents } a progress invoice charged in tax (the version the client has).
  def charged_taxes(invoice) = (@charged_taxes ||= {})[invoice.id] ||= invoice.charged_tax_by_rate

  # What credits that went out (on other invoices) have taken of each progress invoice, per rate.
  def taxes_credited
    @taxes_credited ||= used_credits.where(source_invoice_id: @progress.map(&:invoice_id).uniq)
                                     .pluck(:source_invoice_id, :amount_cents, :tax_rates)
                                     .each_with_object(Hash.new(0)) { |(id, cents, rates), sums| self.class.rates_from(rates).each { sums[[ id, _1 ]] += cents } }
  end

  # What credits that went out (on other invoices) carry of each progress invoice's tax, per rate.
  def taxes_carried
    @taxes_carried ||= used_credits.where(source_invoice_id: @progress.map(&:invoice_id).uniq)
                                    .pluck(:source_invoice_id, :tax_charged).each_with_object(Hash.new(0)) do |(id, taxes), sums|
      taxes.each { sums[[ id, Pricing::TaxRate.new(name: _1["name"], percent: _1["percent"]) ]] += _1["cents"].to_i }
    end
  end

  # A line's subtotal in its document's currency, without loading its document again.
  def subtotal(line)
    currency = case line
    when JobLineItem then @jobs_by_id[line.job_id]&.currency
    when InvoiceLineItem then line.invoice.currency
    else quote&.currency
    end
    self.class.subtotal_cents(line, currency || line.document_currency)
  end

  # Progress held on a line, net: what's on invoices that aren't void, less what's been credited.
  def held(lines) = lines.sum { [ amount_cents(_1) - @used.fetch(_1.id, 0) - refunded_of(_1).first, 0 ].max }

  # { line key => net charged } for an invoice: the version the client was sent while it's being
  # revised (Invoice#charged_by_key).
  def charged(invoice) = (@charged ||= {})[invoice.id] ||= invoice.charged_by_key

  def billed_job_line_ids = @billed_job_line_ids ||= @finals.filter_map(&:job_line_item_id).to_set

  def sent_finals = @sent_finals ||= @finals.select { _1.invoice.sent_at }

  # Nothing to do, and no job line left to bill that comes to anything (a job completed with none of
  # it done has only $0 left).
  def nothing_worth_billing?
    @quote_lines.values.none? { _1.to_do_quantity.positive? } &&
      @job_lines.values.none? { !billed_job_line_ids.include?(_1.id) && !dead?(_1) && subtotal(_1).positive? }
  end

  def net_price(cents, percent) = cents.to_i * (100 - percent.to_d) / 100
  def home_quote_line(line) = @quote_lines[line.quote_line_item_id || @job_lines[line.job_line_item_id]&.claim&.quote_line_item_id]

  # In memory only, on records of its own (if_dropped): what a line reads as, never
  # its stored counters, which only JOB-09's claims change.
  def suppose_dropped(line:, job:)
    suppose_line(line.id, dropped: @quote_lines.fetch(line.id).to_do_quantity) if line
    return unless job

    @job_lines.values.filter_map { _1.claim if _1.job_id == job.id }.group_by(&:quote_line_item_id).each do |id, claims|
      freed = claims.sum { _1.quantity.to_d }
      suppose_line(id, dropped: freed, freed:) if @quote_lines.key?(id)
    end
    @jobs_by_id.fetch(job.id).status = "cancelled"
    @kept_claims.reject! { _1.job_id == job.id }
  end

  def suppose_line(id, dropped:, freed: 0)
    line = @quote_lines.fetch(id)
    not_going_ahead, claimed = line.not_going_ahead_quantity.to_d + dropped, line.claimed_quantity.to_d - freed
    line.define_singleton_method(:not_going_ahead_quantity) { not_going_ahead }
    line.define_singleton_method(:claimed_quantity) { claimed }
  end

  # The job lines on live jobs doing this quote line.
  def live_job_lines(line) = @job_lines.values.select { _1.claim&.quote_line_item_id == line.id && @jobs_by_id[_1.job_id].status != "cancelled" }

  def round(value) = value.to_d.round(0, Money::ROUNDING).to_i

  def work_invoices = Invoice.where(quote_id: quote&.id, kind: "work").where.not(status: "void").where.not(id: @except_id)

  def earlier_parts = @earlier_parts ||= work_invoices.order(:id).pluck(:quote_discount_parts).flatten

  # Each quote line's part of the quote's discount, as the quote spreads it.
  def line_parts = @line_parts ||= quote.current_line_items.zip(kept_totals.lines).to_h { |item, result| [ item.id, (result.subtotal - result.taxable).cents ] }
end
