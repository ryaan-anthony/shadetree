# Known ways to break the money code, one small change each (script/money/mutate). The tests must
# fail for every one. `find` is copied from the file and must occur exactly once, so a mutation whose
# code has moved on fails loudly instead of testing nothing: update it, or replace it with one for
# the new code. When you add a rule about money, add the change that would break it.
#
# [ id, file, find, replace ]
MUTATIONS = [
  # PAY-09: refunds, what each was for, and the one definition of what's due.
  [ "F01", "app/models/invoice.rb", "deposit_released_cents.to_i + refund_credit_cents.to_i + refund_review_cents.to_i", "deposit_released_cents.to_i + refund_review_cents.to_i" ],
  [ "F02", "app/models/invoice.rb", "refund_credit_cents.to_i + refund_review_cents.to_i\n", "refund_credit_cents.to_i\n" ],
  [ "F03", "app/models/invoice.rb", "\"- invoices.refund_credit_cents - invoices.refund_review_cents, 0)", "\"- invoices.refund_credit_cents, 0)" ],
  [ "F04", "app/models/concerns/invoice_refunds.rb", ".select(&:owed_back?).sum", ".sum" ],
  [ "F05", "app/models/concerns/invoice_refunds.rb", "refund.settled_cents = refund.amount_cents - left.clamp(0, refund.amount_cents)", "refund.settled_cents = 0" ],
  [ "F06", "app/models/concerns/invoice_refunds.rb", "def review_room_cents(refund) = [ refund.undecided_cents, refund_review_cents ].min", "def review_room_cents(refund) = refund.amount_cents" ],
  [ "F07", "app/models/concerns/invoice_refunds.rb", "kind == \"owed_back\" && balance.cents < decision.amount_cents", "false" ],
  [ "F08", "app/models/concerns/invoice_refunds.rb", "    refund.live_decisions.each { reverse!(_1, reason:, by:) }\n", "" ],
  [ "F09", "app/models/billing_ledger.rb", "- @used.fetch(progress_line.id, 0) - refunded_of(progress_line).first", "- @used.fetch(progress_line.id, 0)" ],
  [ "F10", "app/models/concerns/invoice_refunds.rb", "list.select(&gone).filter_map { known[_1[\"id\"]] }.reject(&:failed?)", "list.select(&gone).filter_map { known[_1[\"id\"]] }" ],
  [ "F12", "app/models/billing_ledger.rb", "    owed -= settled\n", "" ],
  [ "F11", "app/models/concerns/invoice_refunds.rb", "reminder_round: reminder_round + 1", "reminder_round: reminder_round" ],
  [ "F13", "app/models/invoice.rb", "due_on: ...today, refund_review_cents: 0", "due_on: ...today" ],
  [ "F14", "app/models/automation.rb", "%w[sent partially_paid], refund_review_cents: 0,", "%w[sent partially_paid]," ],
  [ "F15", "app/models/quote_progress.rb", "- owed - refunded\n", "- owed\n" ],
  # What's over-billed, and what to do about it (#756, #771, #772).
  [ "V01", "app/models/quote_progress.rb", "[ ledger.uncredited_with_tax.values.sum - credited, 0 ].max", "[ ledger.uncredited_with_tax.values.sum, 0 ].max" ],
  [ "V02", "app/models/quote_progress.rb", ".max + no_room", ".max" ],
  [ "V03", "app/models/billing_ledger.rb", "credited_with_tax(_1) - refunded_of(_1).sum, 0 ].max ] }", "credited_with_tax(_1), 0 ].max ] }" ],
  [ "V04", "app/models/owed_to_client.rb", "item.total_cents <= cents + ROUNDING && ", "" ],
  [ "V05", "app/models/quote_deposits.rb", "quote.closed? && progress.forward_cents.zero?", "quote.closed?" ],
  [ "V06", "app/models/billing_ledger.rb", "_1.to_do_quantity.positive? } && @finals.all? { _1.invoice.sent_at }", "_1.to_do_quantity.positive? }" ],
  [ "V07", "app/models/billing_ledger.rb", "@forecast ? credits : credits.where", "credits.where" ],
  [ "V08", "app/models/quote_progress.rb", " + credited_twice_cents + [", " + [" ],
  [ "V09", "app/models/quote_deposits.rb", "(left - coming - over_applied).clamp(0, left)", "(left - coming).clamp(0, left)" ],
  [ "V10", "app/models/quote_deposits.rb", "still_expected if quote.series.planned_count || quote.series.made_all?", "still_expected" ],
  [ "V11", "app/models/job_deposits.rb", "drafts.any? && !WorkBilling.billable?(job) ? drafts", "false ? drafts" ],
  [ "V12", "app/models/concerns/billing_credits.rb", "spare = deposits ? deposits.spare + deposits.unused : 0", "spare = 0" ],
  [ "V13", "app/models/quote_deposits.rb", " && !(deposits.any? { _1.over_applied.positive? } && work_to_come?)", "" ],
  [ "V14", "app/models/quote_deposits.rb", "spare > rounding_cents ? spare : 0", "spare" ],
  # Money: rounding, splitting.
  [ "M01", "app/models/money.rb", "ROUNDING = BigDecimal::ROUND_HALF_UP", "ROUNDING = BigDecimal::ROUND_DOWN" ],
  [ "M02", "app/models/money.rb", "[ -(share - share.floor), index ]", "[ (share - share.floor), index ]" ],
  [ "M03", "app/models/money.rb", "[ -(share - share.floor), index ]", "[ -(share - share.floor), -index ]" ],
  [ "M04", "app/models/money.rb", "order.first(remainder.abs)", "order.first(0)" ],
  # A document's totals: discounts, tax, inclusive prices, shares.
  [ "T01", "app/models/pricing/document_totals.rb", "map { |amount, off| amount - off }", "map { |amount, off| amount }" ],
  [ "T02", "app/models/pricing/document_totals.rb", "taxable = line_subtotals.zip(spread).map { |amount, share| amount - share }", "taxable = line_subtotals.zip(spread).map { |amount, share| amount }" ],
  [ "T03", "app/models/pricing/document_totals.rb", "(rate.percent / 100) - prior_tax,", "(rate.percent / 100)," ],
  [ "T04", "app/models/pricing/document_totals.rb", "(base + prior_base) * (rate.percent / 100)", "base * (rate.percent / 100)" ],
  [ "T05", "app/models/pricing/document_totals.rb", ".round(half: :up).to_i, currency) # exact", ".floor.to_i, currency) # exact" ],
  [ "T06", "app/models/pricing/document_totals.rb", "off + [ check_currency(line.share), amount - off ].min", "off + check_currency(line.share)" ],
  [ "T07", "app/models/pricing/document_totals.rb", "[ off, amount ].min", "off" ],
  # The billing ledger: what's left, credited, over-billed, and the quote's discount.
  [ "L01", "app/models/billing_ledger.rb", "[ amount_cents(progress_line) - @used.fetch(progress_line.id, 0) - refunded_of(progress_line).first, 0 ].max", "amount_cents(progress_line)" ],
  [ "L02", "app/models/billing_ledger.rb", "amount = [ left[progress], cap, *rates.map { bases[_1] } ].min", "amount = [ left[progress], cap ].min" ],
  [ "L03", "app/models/billing_ledger.rb", "amount = [ left[progress], cap, *rates.map { bases[_1] } ].min", "amount = [ left[progress], *rates.map { bases[_1] } ].min" ],
  [ "L04", "app/models/billing_ledger.rb", "rates.each { bases[_1] -= amount }", "rates.each { bases[_1] -= 0 }" ],
  [ "L05", "app/models/billing_ledger.rb", "[ own, (left_cents(quote_line) if quote_line) ].compact.min.clamp(0..)", "own.clamp(0..)" ],
  [ "L06", "app/models/billing_ledger.rb", "quantity_value(line, line.not_going_ahead_quantity) - billed) -", "0 - billed) -" ],
  [ "L07", "app/models/billing_ledger.rb", "whole.positive? ? round(full_quote_discount_cents * values.sum { _1 * _2 } / whole.to_d) : 0", "full_quote_discount_cents" ],
  [ "L08", "app/models/billing_ledger.rb", "quote_discount_cents - earlier_parts.sum { _1[\"cents\"].to_i }", "quote_discount_cents" ],
  [ "L09", "app/models/billing_ledger.rb", "(target - earlier.sum(&:discount_share_cents)).clamp(0..)", "target" ],
  [ "L10", "app/models/billing_ledger.rb", "/ 100) - given).clamp(", "/ 100)).clamp(" ],
  [ "L11", "app/models/billing_ledger.rb", "over, owed = 0, owed + over if nothing_left_to_bill?", "" ],
  [ "L12", "app/models/billing_ledger.rb", "work_left_cents - uncredited_cents - outstanding_cents <= 0", "work_left_cents - outstanding_cents <= 0" ],
  [ "L13", "app/models/billing_ledger.rb", "over = parts.sum { |group, cents| [ cents - full[group], 0 ].max }", "over = 0" ],
  [ "L14", "app/models/billing_ledger.rb", "def held(lines) = lines.sum { [ amount_cents(_1) - @used.fetch(_1.id, 0) - refunded_of(_1).first, 0 ].max }", "def held(lines) = lines.sum { amount_cents(_1) }" ],
  [ "L15", "app/models/billing_ledger.rb", "/ base.to_d) - @tax_carried[[ invoice.id, rate ]]).clamp(0..)", "/ base.to_d)).clamp(0..)" ],
  [ "L16", "app/models/billing_ledger.rb", "owed += discount_left_over_cents unless job", "" ],
  [ "L17", "app/models/billing_ledger.rb", " && !work_invoices.exists?(sent_at: nil)", "" ],
  [ "L18", "app/models/billing_ledger.rb", "next cents if quote.prices_include_tax", "" ],
  [ "L24", "app/models/billing_ledger.rb", "return 0 unless discount_settled? && net_outstanding_cents.negative?", "return 0" ],
  [ "L25", "app/models/owed_to_client.rb", "@ledger.takes_discount_left?(item)", "true" ],
  [ "L27", "app/models/owed_to_client.rb", "invoices.sum { _1.amount_paid_cents + _1.balance.cents } < cents", "false" ],
  [ "L28", "app/models/owed_to_client.rb", "cents + item.refund_credit_cents == @discount", "cents == @discount" ],
  [ "L29", "app/models/owed_to_client.rb", "paid.any? ? :refund_then_bill_again : :bill_all_again", ":bill_all_again" ],
  [ "L26", "app/models/owed_to_client.rb", "elsif unpaid.any? then :refund_later", "" ],
  [ "L19", "app/models/billing_ledger.rb", "return fraction if kept.empty?", "return fraction" ],
  [ "B90", "app/models/concerns/billing_credits.rb", "    max = most_keeping_credits(ledger, finals, plan, back, min, max) if !progress? && ledger.progress.any?\n", "" ],
  [ "L20", "app/models/billing_ledger.rb", "(home = home_quote_line(_1)) && group_of(home) == group", "group_of(home_quote_line(_1)) == group" ],
  [ "L21", "app/models/billing_ledger.rb", ": claim.invoice_line_item&.quantity.to_d", ": claim.quantity.to_d" ],
  [ "L22", "app/models/billing_ledger.rb", "all_done? && nothing_worth_billing? &&", "all_done? && nothing_left_to_bill? &&" ],
  # Credits and the discount on an invoice.
  [ "C01", "app/models/concerns/billing_credits.rb", "net = net_by_line(priced).transform_values { [ _1, 0 ].max }", "net = net_by_line(priced).transform_values { 0 }" ],
  [ "C02", "app/models/concerns/billing_credits.rb", "applied = (quote_discount_chosen_cents || 0).clamp(min, max)", "applied = (quote_discount_chosen_cents || 0).clamp(0, max)" ],
  [ "C03", "app/models/concerns/billing_credits.rb", "applied = (quote_discount_chosen_cents || 0).clamp(min, max)", "applied = [ quote_discount_chosen_cents || 0, min ].max" ],
  [ "C04", "app/models/concerns/billing_credits.rb", "must = (cents - (work[group] - owed[group]).clamp(0..)).clamp(0..)", "must = 0" ],
  [ "C05", "app/models/concerns/billing_credits.rb", "\"cents\" => -part.cents } if part.positive?", "\"cents\" => part.cents } if part.positive?" ],
  [ "C06", "app/models/concerns/billing_credits.rb", "item.discount_share_cents = [ left, BillingLedger.subtotal_cents(item, currency).clamp(0..) ].min", "item.discount_share_cents = 0" ],
  [ "C07", "app/models/concerns/billing_credits.rb", "credits_for([ totals(after_tax: false).total.cents, 0 ].max, position:)", "credits_for(10**9, position:)" ],
  [ "C08", "app/models/concerns/billing_credits.rb", "capacity: net[_1], free: net[_1] - taken[_1])", "capacity: net[_1], free: net[_1])" ],
  # Placing the discount.
  [ "D01", "app/models/quote_discount_plan.rb", "[ group, [ owed, capacity(group) ].min ]", "[ group, owed ]" ],
  [ "D02", "app/models/quote_discount_plan.rb", "_1.public_send(kind) - @placed[_1.key], 0 ].max", "_1.public_send(kind), 0 ].max" ],
  [ "D03", "app/models/quote_discount_plan.rb", "amount = [ cents, rooms.sum(&:last) ].min", "amount = cents" ],
  # Making invoices.
  [ "W01", "app/models/work_billing.rb", "lines.select { _1.to_do_quantity.positive? && !billed.include?(_1.id) }", "lines.select { _1.to_do_quantity.positive? }" ],
  [ "W02", "app/models/work_billing.rb", "[ _1, _1.to_do_quantity, true ]", "[ _1, _1.quantity, true ]" ],
  [ "W03", "app/models/work_billing.rb", "targets = rows.map { |_, left| (left * share / 100)", "targets = rows.map { |_, left| (left)" ],
  [ "W04", "app/models/work_billing.rb", "room = work[group] - owed[group] - outstanding.fetch(group, 0)", "room = work[group]" ],
  [ "W05", "app/models/work_billing.rb", "final: !billed.include?(line.id), tax_rates: rates)", "final: !billed.include?(line.id), tax_rates: rates)\n      item.quantity = item.quantity.to_d * 2 if line.claim.nil?" ],
  [ "W06", "app/models/work_billing.rb", "final: !billed.include?(line.id), tax_rates: rates)", "final: !billed.include?(line.id), tax_rates: rates)\n      item.unit_price_cents *= 2 if line.claim&.quote_line_item&.not_going_ahead_quantity.to_d.positive?" ],
  # Deposits.
  [ "P01", "app/models/quote_deposits.rb", "def left = invoice.sent_at ? [ paid - applied, 0 ].max : 0", "def left = invoice.sent_at ? paid : 0" ],
  [ "P02", "app/models/quote_deposits.rb", "def left = invoice.sent_at ? [ paid - applied, 0 ].max : 0", "def left = invoice.sent_at ? [ amount - applied, 0 ].max : 0" ],
  [ "P03", "app/models/quote_deposits.rb", "def over_applied = [ applied - paid, 0 ].max", "def over_applied = 0" ],
  [ "P04", "app/models/quote_deposits.rb", "def room_cents = [ still_expected_cents - unapplied_cents, 0 ].max", "def room_cents = still_expected_cents" ],
  [ "P05", "app/models/quote_deposits.rb", "amount = [ deposit.left, cap ].min", "amount = deposit.left" ],
  [ "P06", "app/models/concerns/deposit_invoice.rb", "refunded = [ deposit_refunded_applied_cents.to_i, applied - paid, taken_back ].max", "refunded = deposit_refunded_applied_cents.to_i" ],
  [ "P07", "app/models/concerns/deposit_invoice.rb", "deposit_released_cents: deposit_released_cents + rest", "deposit_released_cents: rest" ],
  # Change orders and "Billed as used".
  [ "O01", "app/models/quote_change_order.rb", "job_line_items.unit_price_cents <= quote_line_items.unit_price_cents", "job_line_items.unit_price_cents >= quote_line_items.unit_price_cents" ],
  [ "O02", "app/models/quote_change_order.rb", "(quantity && quantity[1] > quantity[0])", "(quantity && quantity[1] > quantity[0] + 1000)" ],
  [ "O03", "app/models/quote_change_order.rb", "(price && price[1] > price[0])", "(price && price[1] < price[0])" ],
  [ "O04", "app/models/quote_change_order.rb", "floor = line.claimed_quantity.to_d + line.not_going_ahead_quantity.to_d", "floor = 0" ],
  [ "O05", "app/models/quote_change_order.rb", "def total_change_cents = (after_total_cents || kept_totals.total.cents) - before_total_cents", "def total_change_cents = (after_total_cents || totals.total.cents) - before_total_cents" ],
  # The figures everyone reads (QTE-09).
  [ "Q01", "app/models/quote_progress.rb", "work_total = billed + still", "work_total = billed" ],
  [ "Q02", "app/models/quote_progress.rb", "quantity: job_line ? line.quantity : line.to_do_quantity,", "quantity: line.quantity," ],
  [ "Q03", "app/models/quote_progress.rb", "invoice.quote_discount_applied = \"all\"", "invoice.quote_discount_applied = nil" ]
].freeze

# Mutations no test catches yet, reported but not failing. Each may be a real gap or a change that
# can't matter (another rule holds the same line); nobody has shown which. Take one off this list
# once a test catches it, or drop the mutation once it's shown to change nothing.
KNOWN_GAPS = %w[L04 L05 L12 P07 Q03 W01 W04].freeze
