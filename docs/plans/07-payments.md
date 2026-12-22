# 07 · Invoices & payments

## Purpose

Get the business paid faster: turn completed work into an invoice in one tap, let the client pay
online by card from the invoice link, and keep an accurate picture of who owes what.

## Current state

Nothing implemented. The original plan bundled client payments with a large set of features
(saved cards, partial payment plans, payment schedules, tips, multiple providers).

## Requirements

### Invoices
- **R1** Create an invoice from a job, from an approved quote, or from scratch (with JOB-09, a
  quote's invoice bills its completed jobs: R17). Line items,
  discounts and taxes behave exactly as on quotes.
- **R2** Invoice fields: number (sequential per business, prefix configurable), issue date, due
  date (from payment terms: due on receipt, net 7/15/30, custom), message, terms, internal notes.
- **R3** Statuses: Draft → Sent → (Viewed) → Partially paid → Paid, plus Void. Overdue is derived
  from the due date.
- **R4** A sent invoice can be edited only by voiding and re-issuing, or by explicit revision,
  keeping an audit of changes. Paid invoices are locked.
- **R5** Invoice list with filters (status, overdue), search and totals outstanding.
- **R17** An invoice bills completed work: a job's bills that job, and a quote's bills all its
  completed jobs not yet billed, again as more finish. Staff choose how much of a quote's
  discount each takes (the last takes the rest), progress billing stays (credited when the work is billed; over-billing is credited
  on the next invoice), and nothing is billed twice (locks and a database backstop).
- **R18** A deposit is an invoice against an approved quote, not tied to work; later invoices for
  the quote credit it until it's used up.

### Delivery
- **R6** Send by email (button to client link + PDF), or copy link. Branded PDF matches web view.
- **R7** Client invoice page shows business, items, totals, amount paid, balance due, due date,
  and — if online payments are enabled — a Pay button.

### Online payments
- **R8** A business connects a payment account with the provider through a hosted onboarding
  flow. Shadetree never handles raw card data.
- **R9** Money from client payments goes to the business's own account; the business is the
  merchant of record.
- **R10** Clients can pay the balance (or, if allowed, a custom partial amount) by card; wallets
  (Apple/Google Pay) where the provider supports them. Bank transfer (ACH) is optional/backlog.
- **R11** Successful payment marks the invoice accordingly, emails a receipt to the client and
  notifies the business. Payment status is driven by the provider's confirmations, not by the
  browser redirect.
- **R12** Payments are idempotent: double-clicks, retries, or delayed confirmations never
  double-record.

### Recorded payments & balances
- **R13** Staff can record offline payments (cash, check, card in person, Zelle, Venmo, Cash App,
  bank transfer, other) with date, amount, method and reference; and delete a mis-recorded one
  (audited).
- **R14** Partial payments are supported; balance and status update automatically.
- **R15** A client's outstanding balance is visible on the client page and in totals.

### Refunds
- **R16** Refunds are performed in the provider's dashboard at launch; Shadetree reflects
  refunds it is notified of on the invoice. A person decides what each one was for before it changes
  what's due or what a quote owes the client (PAY-09; owner, 2026-12-22).

## Decisions

| # | Decision | Rationale |
| --- | --- | --- |
| D1 | One payment provider at launch (Stripe recommended, Connect with hosted onboarding). | Hosted onboarding + hosted card fields keep us out of PCI scope; one integration to maintain. |
| D2 | No saved cards, autopay, payment plans or tips at launch. | Each is valuable but not required to close the loop. |
| D3 | Offline payments are first-class. | Cash and check are still common in the target market. |
| D4 | Refunds initiated in the provider dashboard at launch. | Rare, high-risk operation; avoid building UI until needed. |
| D5 | Every progress invoice shows the client the quote's total, any changes since (its jobs' Values and the work not in a job), what went out before it (the sent version of one being revised), this invoice and what's left, with the share billed, on the page and PDF; none on a void one. "Create progress invoice" asks "Bill N% of what's left" (each line keeps its quantity at N%, its price lowered to the cent if that charges more than N% of what's left) and is a visible Secondary on the quote page (owner, 2026-12-01, #506). | Customers always see what is being done and what it costs; owners bill a deposit without quantity maths. Explanation only: PAY-08's arithmetic is unchanged. |
| D6 | Discount labels on progress (#507, the issue's expectations): progress prices "include your share of the quote's discount" while some is still to come and no "Quote discount" row shows it; the field reads "Quote discount not applied yet" where an invoice is created with it, and on the draft "Quote discount to apply now" (PLT-25's wording), an amount box with Apply all where typing 0 applies it later, always shown, with "Remaining unapplied quote discount: $Y" under it, read-only (owner, 2026-12-19, PLT-25); a finishing invoice says, on its draft and beside its quote discount field, that it applies the rest of the discount and that progress billed earlier is taken off too. "Create invoice" on a completed job makes the draft straight away, with no confirmation or dialog, whether or not it finishes the quote; how much of the discount to apply now is asked in the draft's quote discount field (owner, 2026-12-19, PLT-29). | The totals were right; the words misled. The draft can still be changed or deleted (owner audit I-1a). |

## Specifications

| ID | Title | Milestone | Depends on |
| --- | --- | --- | --- |
| [PAY-01](../specs/payments/PAY-01-invoice-builder.md) | Invoice builder | M4 | QTE-01, JOB-01 |
| [PAY-02](../specs/payments/PAY-02-send-invoice.md) | Send invoice & client invoice page | M4 | PAY-01, QTE-02, PLT-12, NTF-01 |
| [PAY-03](../specs/payments/PAY-03-connect-payments.md) | Connect online payments | M4 | CAT-01, ACC-04 |
| [PAY-04](../specs/payments/PAY-04-online-payment.md) | Client pays online | M4 | PAY-02, PAY-03 |
| [PAY-05](../specs/payments/PAY-05-recorded-payments.md) | Recorded payments & balances | M4 | PAY-01 |
| [PAY-06](../specs/payments/PAY-06-billing-completed-work.md) | Billing completed work | M6 | JOB-09, PAY-01 |
| [PAY-07](../specs/payments/PAY-07-deposits.md) | Deposits | M6 | PAY-08, PAY-05, QTE-09 |
| [PAY-08](../specs/payments/PAY-08-progress-billing-discount-shares.md) | Progress billing and discount shares | M6 | PAY-06 |
| [PAY-09](../specs/payments/PAY-09-refunds.md) | Refunds on record | M6 | PAY-04, PAY-05, PAY-08, QTE-09 |

## Backlog (M6)

- Deposits required on quote approval (deposits themselves: PAY-07).
- Overdue invoice reminders (automatic, configurable).
- ACH / bank debit; saved payment methods; autopay for recurring jobs.
- Tips on payment.
- Refunds from within Shadetree.
- Batch invoicing (e.g. all completed visits this month for a property manager).
- Accounting export/sync (QuickBooks, Xero).

## Open questions

1. **Provider (G2):** Stripe Connect Standard vs Express. Standard gives businesses their own
   dashboard (less support for us); Express gives a smoother onboarding. Recommend Standard.
   **(blocking for PAY-03)**
2. **Platform fee (see 09-billing):** do we take an application fee on client payments, e.g. on
   Free plan only? Affects PAY-04 copy and pricing page.
3. Do we pass card fees to clients (surcharging)? Legal varies by state; recommend no at launch.
4. Can clients pay a partial amount of their own choosing? Recommend business-level toggle,
   default off.
