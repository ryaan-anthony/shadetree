---
id: PAY-07
title: Deposits
domain: payments
milestone: M6
depends_on: [PAY-08, PAY-05, QTE-09]
---
# PAY-07 · Deposits

> Requirements: [07-payments](../../plans/07-payments.md) R18; [05-quotes](../../plans/05-quotes.md) R22

## Summary

Many jobs need money up front: materials, a booking fee. A deposit is an invoice against an
approved quote, not tied to any work. Later invoices for that quote's work credit it until it's
used up, so the client never pays twice and always sees how much of the deposit is left.

## User stories

- As an owner, I want to take 30% before I order materials.
- As a client, I want my deposit taken off the bill when the work is done.

## Acceptance criteria

- [x] **Take a deposit** on an approved quote makes a deposit invoice for a fixed amount or a
      percent of the quote's total, at most still expected (QTE-09) less deposits not yet
      applied; for a series, still expected is the occurrences left, or the first one with no end
      (JOB-10). It has one untaxed line ("Deposit for Q-0004"), is due on receipt (#645), is sent
      and paid like any invoice, and is marked as a deposit on staff and client pages. Several.
- [x] Billing before any work is done becomes "Take a deposit"; progress billing (PAY-08) stays
      for work under way.
- [x] Work invoices for the quote (PAY-06, job and quote alike, not progress invoices) apply what's
      been paid of its deposits and not yet applied, as a PAY-08 credit after tax ("Deposit
      applied −$300.00"), after the pre-tax progress and over-billed credits, up to the invoice's
      total due, oldest deposit first, until used up. A draft works it out again when sent.
- [x] A credit applied to an invoice that's later voided is free to apply again. The $0 rule
      looks at the total before credits; a sent invoice the deposit fully covers is Paid (PAY-08).
- [x] If a refund or a lost dispute (PAY-04) leaves less paid on a deposit than has been applied,
      sent invoices don't change: the quote shows "Deposit over-applied $X", and the next work
      invoice for the quote takes it back as a positive adjustment, "Deposit refunded +$X" (a
      take-back credit). With no work invoice left to come, **Take back** on the quote makes a
      take-back invoice for it. Money applied stays settled, even after a void: the deposit
      never asks for it again; a refund of the unapplied part is asked again, as on any invoice.
- [x] When the quote closes (QTE-09), nothing left to charge (#771), with deposit money unused, staff see "Unused deposit $X" on
      the quote. Refunds stay in the provider's dashboard (07-payments D4).
- [x] The client's quote page shows deposits paid, applied and left (QTE-09); both sides see what the work left won't use before the last invoice (owner, 2026-12-26).
- [x] #645 (owner, D1, M5): a job without a quote takes deposits the same way ($ or % of the job's
      total, at most its value less what's billed and deposits not yet applied), on its own work
      invoices; the job page shows paid, taken off and left.
- [x] Deposits count in the client's balance and the invoice list as any invoice does; the export
      marks deposit invoices and lists credits applied (new columns at the end).
- [x] Owners, Admins and ACC-07 roles with office access take deposits; technicians can't
      (tested). Another business's quotes are not found.
- [x] Works at 360 px. Tests: fixed and percent, the cap, several deposits, credit after tax,
      partly paid deposits, oldest first, a recompute at send, a void, a refund after applying,
      unused money, the race under PAY-06's lock, roles, tenancy.

## Out of scope

- Requiring a deposit to approve (05-quotes backlog). Refunds from Shadetree. Take back on a job.

## Decisions

- A deposit is money taken up front: an invoice against the quote, not tied to any work; later
  invoices credit it until it's used up. Once deposits exist, upfront billing becomes "take a
  deposit"; this spec defines how progress invoices and deposits are credited (owner, 2026-11-22).
- A deposit isn't taxed; tax is charged on the work's invoices and the deposit credited after tax
  (owner, 2026-11-22).
- Only what's been paid of a deposit is credited; an unpaid deposit stays owed on its own
  (owner, 2026-11-22).
- The cap is still expected less deposits not yet applied; for a recurring quote with no end
  date it counts the first occurrence only (owner, 2026-11-22).
- With several, the oldest is applied first; asking at approval is later (owner, 2026-11-22).
- A refund after a deposit was applied is taken back on the next work invoice, shown as
  "Deposit refunded +$X". Deposits credit work invoices only, not progress invoices
  (owner, 2026-11-22).
- A deposit with payments can't be voided: with nothing left for it to come off, staff press
  **Stop asking for the rest**; it's never released on its own (owner, 2026-12-02).
- With no end, a series' deposit is at most one visit's price, a percent of one (owner, 2026-12-02).

## Implementation notes

- Adds `deposit` and `take_back` to `invoices.kind`, and PAY-08 `invoice_credits` of those kinds
  (− and +) pointing at the deposit, under PAY-06's lock, after progress and over-billed. After
  tax: `total_due` moves by them; `ZeroTotalGuard` looks at the total before credits.
- `QuoteDeposits`: deposits, the cap, a work invoice's credits (at each draft save and at send,
  under the quote's lock; a deposit's payment or refund reworks the drafts). QTE-09's figures use
  `DocumentTotals#charged`, the total before deposits; deposits are their own rows.
- A deposit owes total − paid − refunded after applying − released (`covered_cents`, `OWED_SQL`;
  `DepositInvoice#deposit_settlement`): a refund after applying stays settled as paying lowers the
  balance; past what's applied (a void) it's released. Its pages add rows for these.
- A series: cap from `SeriesProgress` (no end: one visit). A lone job: `JobDeposits`.
- Progress isn't capped by deposits; the dialog says "Bill at most $X" once one is paid.
- The cap counts each deposit's owed and left. A deposit credit is held to the total before
  deposits plus take-backs, so none sits unused beside a take-back and a due is never below zero.
- A take-back invoice: one untaxed line, `deposit_invoice_id`; a draft holds its amount. Take back
  shows only with no work left to bill and no unsent work invoice.
- A deposit applied on a sent invoice is voided only after it. A work invoice billing the last of
  the work warns of unpaid deposits: Void, or Stop asking for the rest if it has payments.
- Work under way: a job in progress or done, or a work or progress invoice sent.
