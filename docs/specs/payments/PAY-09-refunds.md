---
id: PAY-09
title: Refunds on record
domain: payments
milestone: M6
depends_on: [PAY-04, PAY-05, PAY-08, QTE-09]
---
# PAY-09 · Refunds on record

> Requirements: [07-payments](../../plans/07-payments.md) R12–R16

## Summary

A refund today makes a paid invoice look unpaid, even when the money was owed back, and a cash
refund erases part of the payment. Refunds become their own entries, a person decides what each one
was for, and only that decision changes what's due or what a quote owes the client (#764).

## User stories

- As an owner, I want to give a client their money back without the app saying they owe it again.
- As an owner, I want to see who decided what a refund was for, and undo it if that was wrong.
- As a client, I want to see what I paid and what came back, and never be asked for it by mistake.

## Acceptance criteria

- [x] **Record a refund** on a recorded payment takes an amount, date, reason and what it was for. The
      payment keeps its amount; changing or deleting one is only for fixing a mistake.
- [x] A refund the payment provider reports goes on the payment and invoice its charge belongs to,
      never by guessing from the client, amount or quote. A charge that isn't for one of our invoices
      is ignored, as now. One that comes before its payment is retried.
- [x] That refund is **Needs review** until a person decides, even if the quote owes the client exactly
      that much. The team is notified, and the invoice and Home show a review card with the amount,
      date, invoice and what its quote owes the client.
- [x] While any of it needs review the invoice isn't overdue or in overdue totals, no reminder goes
      out for it (one already scheduled is skipped), and the client's page shows the refund with
      nothing to pay for it. The client's other invoices keep their reminders.
- [x] The card offers, for all or part of the refund:
      - **It was owed back**: makes a credit on this invoice for that amount. It lowers what's due,
        and what the quote shows as Owed to the client.
      - **They still owe it**: no credit; the quote is unchanged. The amount is due again, so it asks
        for a new due date, and reminders start from that date.
      - **It's part of a dispute**: no credit; it's marked so. A dispute the provider reports is
        already on the payment, so the card says so rather than asking.
- [x] Nothing else changes what a quote owes. Each decision records who, when and why, on the
      invoice's history and the client's timeline.
- [x] Due = total − credits − (collected − refunded), never below zero, everywhere: statuses, filters,
      totals, Home, reminders, the client's page and PDF, receipts and the export.
- [x] A decision can be **reversed** with a reason. If money is due again it asks for a new due date,
      and reminders start from that date. Nothing earlier is edited or removed.
- [x] A refund the provider reports as failed is marked failed and its credit reversed.
- [x] A **Refunded** or **Partly refunded** badge sits beside the status. The first Paid entry stays in
      the history; an invoice with money due never reads Paid.
- [x] Each case in cents, on a $1,000 invoice paid once: refunded as owed back, $0 due; that reversed,
      $1,000; paid again on the same invoice, $0; or the refund failed, $0; or the payment bounced
      with no refund, $1,000.
- [x] "Refund it to them" on a quote (QTE-09) goes once a credit covers it. The Money checks' random
      walk refunds, reverses and pays again, and the books balance.
- [x] Deposits keep PAY-07's rules; a refund of one is never credited to a work invoice by itself.
- [x] Roles that can record payments can record, decide and reverse; others can't. Another business's
      refunds aren't found. The card works at 360 px.
- [x] Refunds recorded before this keep what's due as it is; none is put up for review.

## Out of scope

- Sending money back from Shadetree (backlog), and answering disputes (the provider's dashboard).

## Decisions

- A refund never marks an invoice paid or rewrites the quote (owner, 2026-12-22).
- A refund is never applied to money owed by itself, even when it matches: a person confirms it
  (owner, 2026-12-22).
- Collecting again after a wrong refund happens on the same invoice, with the first payment still
  shown (owner's check, 2026-12-22).
- Keeping a refund separate from the quote makes the money due again, with a new due date, and the
  button says so: "They still owe it" (owner, 2026-12-22).
- A refund or dispute pauses reminders for its own invoice only (owner, 2026-12-22).

## Implementation notes

- #772: a decision changed to "They still owe it" after that work was billed again leaves it billed
  twice: shown as Over-billed, and settled as over-billing is. A progress invoice is advised to be
  voided only while all of it is still owed, never when a refund gave some of it back.
- [ADR 0035](../../adr/0035-refunds-are-entries-people-decide.md). A refund that only gives back an
  overpayment, or a deposit's money PAY-07 bills back, leaves nothing more to pay, so there's nothing
  to decide. A failed card refund needs two more events on the webhook ([runbook](../../runbooks/stripe.md)).
- A credit on a progress invoice means it charged that much less, so the final bill credits that much
  less: money given back is never given twice, and work back on is billed in full.
- Refund notices only say to look: the provider's own list of a payment's refunds is what's kept.
