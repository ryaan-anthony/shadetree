---
id: PAY-01
title: Invoice builder
domain: payments
milestone: M4
depends_on: [QTE-01, JOB-01]
---
# PAY-01 · Invoice builder

> Requirements: [07-payments](../../plans/07-payments.md) R1–R5

## Summary

Turn finished work into an invoice in one tap. Invoices reuse the quote's line-item, discount
and tax behavior, carry payment terms and a due date, and track their status through to paid.

## User stories

- As an owner, I want to invoice a completed job in one tap with everything pre-filled.
- As an admin, I want to create a quick invoice for a walk-in job with no quote.
- As an owner, I want to see what's outstanding and what's overdue.

## Acceptance criteria

- [x] Owners/Admins create an invoice from a job (items from the job), from an approved quote,
      or from scratch for a client/property; sources are linked both ways.
      *A job or quote can be invoiced more than once (progress billing, no special screen).
      With quotes split across jobs, PAY-06 and PAY-08 count what's billed per line, so nothing
      is billed twice.*
- [x] Line items, discounts and taxes behave exactly as in the quote builder (shared behavior,
      not a copy). *`PricedDocument`, `BuiltDocument` and `DocumentLine` (models), `DocumentBuilder`
      (controllers), and the quote builder's partials and script with `scope: "invoice"`.*
- [x] Invoice fields: number (sequential per business, prefix from settings), issue date, payment
      terms (due on receipt, net 7/15/30, the business's usual days, custom date) and computed
      due date, message, terms, internal notes, attachments (e.g. completion photos from the job).
- [x] Statuses: Draft, Sent, Partially paid, Paid, Void; Overdue is derived from due date and
      shown as an indicator. Status changes are recorded.
- [x] Sent invoices can only be changed by revision (recorded, client sees latest) while unpaid;
      invoices with any payment cannot change line items; Void requires a reason.
- [x] Invoice list: filter by status/overdue, search by client/number, totals outstanding and
      overdue for the filtered set.
- [x] Invoices appear on the client and job pages; the job's "Create invoice" prompt (JOB-01)
      works.
- [x] Technicians have no access; tests cover creation paths, totals, status rules, roles and
      tenancy.

## Implementation notes

- Part 1: invoices from a job, an approved quote or scratch; the builder; the invoice's page;
  invoices on job, quote and client pages (with what's owed). Part 2: the list (filters, search,
  totals), revising and voiding sent invoices, attachments from the job's photos.
- **Revising** a sent invoice keeps what was sent as revision N (`InvoiceRevision`) and reopens
  it as the draft of revision N+1, as quotes do (QTE-06); it's sent again with PAY-02. An invoice
  with any payment can't be revised or voided.
- **Void** needs a reason and is for invoices that went out; a draft that never did is deleted.
  Void and reissue is how a sent invoice is corrected at launch (no credit notes).
- **Attachments**: uploads (photos re-encoded, real PDFs, as on quotes: `DocumentAttachments`)
  and photos ticked from the job's visits (JOB-04), which share the visit's stored file.
- The list's totals are what's owed (total less paid) on the sent and partly paid invoices in the
  tab and search shown, and how much of that is overdue.
- Payment terms: due on receipt, net 7/15/30, or a custom date. New invoices take the business's
  "invoice due days": one of the terms when it matches, else its own "Within N days" terms (#509).
  Overdue isn't stored: a sent or partly paid invoice past its due date, for the business's today.
- An invoice from a quote bills the quote's lines as agreed; one from a job bills the job's lines
  as they are now (with changes made on site). Either way it stays with that client. PAY-06
  replaces the quote case: a quote's invoice bills its completed jobs' lines as done, and a
  quote without jobs is billed directly as before (owner, 2026-11-22).
- #289: once a quote or job has an invoice (not void), its page links to that invoice; a second
  invoice is still possible (progress billing) but only as "Create another invoice", with a confirm.
  Under PAY-08 it's a progress invoice, credited when the work is billed.
- #289: payment terms are in words ("Within 15 days"; a chosen date says "14 days after it's
  issued", and the builder states the usual days), for staff and, since 2026-11-22, on clients'
  invoice page and PDF. Invoices already sent show it too: their stored PDFs are made again.

## Decisions

- Clients see the staff wording of the terms on their invoice page and PDF ("Within 15 days",
  "14 days after it's issued") instead of "Net 15", invoices already sent included (owner, 2026-11-22).
- #289 A: a $0.00 invoice can be sent by hand after the confirm step; automations leave it as a
  draft (PAY-02, NTF-04). Built as is (owner, 2026-11-22).
- #508 (a): an invoice with payments still can't be revised or voided. Its banner says the way out
  ("first edit or delete the payment under Payments, or issue a new invoice for the difference"),
  and each recorded payment has a visible **Edit payment** (PAY-05). Credit notes later (owner,
  2026-12-01).
- #520: the invoice list's summary counts drafts apart, as they aren't owed yet: "Nothing awaiting
  payment. 1 draft not sent yet." (owner, 2026-12-01).
- #509: the business's usual days to pay are their own choice of terms ("Within 14 days", stored
  as `net_14`) when they aren't one of the listed ones, so a new invoice starts on them rather
  than on "A date you choose" (owner, 2026-12-01).

## Out of scope

- Sending and client page (PAY-02). Payments (PAY-04, PAY-05). Batch/recurring invoicing,
  deposits, progress billing (backlog).

## Open questions

- ~~Should multiple invoices per job be allowed (progress billing)?~~ Yes, and it stays; PAY-08
  credits progress invoices per line and PAY-07 adds deposits (owner, 2026-11-22).
- Credit notes vs void-and-reissue: recommend void-and-reissue only at launch.
