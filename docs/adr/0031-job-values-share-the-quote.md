# 0031. A quote's jobs are valued together, sharing its discounts by largest remainder

- **Status:** Accepted
- **Date:** 2026-12-02
- **Specs:** JOB-09, PAY-08, PAY-06 (#505, #506, #507)

## Context

Jobs from a quote carry no fixed discounts: PAY-08 shares a line's fixed discount and the quote's
discount out on invoices. So a job's Value (its page, the jobs list, Home, the client page, the
export) showed a number the customer would never be billed (#507). The owner chose to show the
discounted value (06-jobs D9). Worked out job by job with rounding, three $100 jobs from a $300
quote with $100 off came to $200.01: the parts must add up to the quote to the cent. The same sum
(the jobs' Values and the work not in a job) is the basis of the client's progress summary
(07-payments D5), and #505's "above the quote" compares a job with what the quote approved.

## Options considered

1. **Each job alone** (D × its share, rounded): simple, but split jobs drift by cents.
2. **Store each job's share when it's made**: exact once, but every split, completion short,
   cancel or reopen would have to rewrite stored shares.
3. **Work all of a quote's live jobs out together each time** (`QuoteValue`): exact, nothing
   stored but the cached totals, at the cost of reading the quote's jobs.

## Decision

Option 3. `QuoteValue` takes a quote's live jobs and the work not in a job (to do, or billed
straight from the quote) as parts. Each line's fixed discount is split over the parts by quantity,
a line's percent discount is worked out once on the line's whole amount and split by amount,
and the quote's discount (a percent one in dollars, as PAY-08 counts it) by quoted value, each with
`BillingLedger.largest_remainder`; what nobody holds (a shortfall) is unused. Tax is rounded on the
running total part by part (`Pricing::DocumentTotals`' `prior`, as PAY-08's invoices do), so the
parts' tax adds up to the tax on their sum. Work added on site or priced above the quote takes no
discount. Recurring quotes don't share (JOB-10). A cancelled job is valued alone. `Job#totals`
uses it; after any save of a quote's job its siblings' cached totals are refreshed
(`Job.refresh_values!`); a data migration and `bin/rails jobs:refresh_values` backfill. Billing
never reads a job's Value: PAY-08's arithmetic is unchanged.

## Consequences

- The Value, the lists and the export agree, and split jobs add up to the quote. Each job's Value
  matches what its own invoices bill to within a cent: billing rounds shares and tax in the order
  invoices go out (PAY-08), the Value in job order. Together they add up to the quote.
- A save that changes a quote's job's money takes the quote's lock first (JOB-09's order), then
  refreshes its siblings (a few queries); a save that changes no money (a title) doesn't. The export
  works each quote out once per batch.
- A raised price moves only its own job's Value; a change to quantities can move a sibling's
  share by a cent, which the refresh keeps in step.
- The quote's discount share for a job is spread over its quote-tied lines only (per line, as
  PAY-08's invoices take it off the lines charged), never onto work added on site.
- QTE-09 (#572): the quote page's Still expected and a progress invoice's Left to bill are one
  figure (`QuoteProgress#totals`), and it's PAY-08's own: the unsent work drafts plus the rest of the
  work priced as one more work invoice would bill it ("Apply all", progress and over-billing
  credited where PAY-08 can credit them), so a fully billed quote ends at exactly $0 whatever the
  tax mix. QuoteValue gives the Values and, as differences, what work not going ahead and a
  shortfall come to; it leaves work not going ahead out of the rest. Marking it, undoing it, and
  every change that closes or reopens a quote refresh the jobs' cached totals.
- **Cost:** none.

## Amendment (QTE-10, #576, 2026-12-02): prices kept through change orders

A change order can change a line's price while some of it is done or billed. Work completed or
billed keeps the price it had (owner, 2026-11-22); the rest takes the new one. So the quote's value
on PAY-08's base is no longer the quote's own totals:

- When a change applies, each live completed-job or direct-bill claim on a repriced line stores the
  price and percent it had (`job_claims.kept_unit_price_cents`, `kept_discount_percent`, once);
  an open job's line takes the new price and its claim keeps none. A reopened job's claim stays kept
  while its line still carries that price.
- `KeptPrices` values the quote from them: per line, the kept quantities at their prices and the
  rest at the current price, as one priced row, so the quote's discount and tax spread as the
  quote spreads them. With nothing kept it is exactly the quote's own totals.
- It is the base of QTE-09's Approved, PAY-08's discount base and line parts
  (`BillingLedger#kept_totals`), QuoteValue's discount shares and #505's comparison
  (`approved_cents` with the kept price), and a change order's "was" and "new total" (a proposal is
  valued the same way, with open jobs at the new price), so what the client approves is what applies.
- It counts the price the quote had for the work, never an invoice's. `BillingLedger#kept_value_cents`
  is unchanged and still counts invoice amounts, because progress's room (`left_cents`) subtracts
  those same amounts; using it for Approved would take staff's own invoice discounts off twice.
- Overrun work added to a job whose share keeps an older price is billed on its own invoice at the
  current price, rather than at the job line's kept price.
- **Consequence:** Approved + changes − not going ahead − shortfall − billed − extra = Still expected
  = Left to bill holds after additions, reductions and overruns (QTE-10's tests). The quote's
  document (PDF, items, list total) shows current prices; its Approved can be lower or higher.

