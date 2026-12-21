---
id: PLT-29
title: "Detail pages: each action once, and risky ones apart"
domain: platform
milestone: M6
depends_on: [PLT-14, PLT-20]
---
# PLT-29 · Detail pages: each action once, and risky ones apart

> Requirements: [01-platform](../../plans/01-platform.md) R35

## Summary

The owner UI/UX audit of 2026-12-19 found actions shown twice on one page:
- "Send again" on a sent quote.
- "Create invoice" on a completed job.
- "Schedule visit" on a job with nothing booked.

It also found "Cancel job" a few pixels from "Complete", and "Void" next to "PDF" as a plain
grey button while "Cancel job" is red. PLT-20 made each fact show once. Do the same for
actions, and settle where the risky ones sit. Triage:
[owner audit triage](../../audits/owner-ux-audit-triage.md) (Q-3b, I-1a, I-1c, S-2a, S-2b,
I-4a, I-4c). Mockup: [detail-actions](../../mockups/app/detail-actions.html).

## User stories

- As an owner, I want one place to do each thing, so I don't wonder whether two buttons differ.
- As an owner, I want the buttons that undo work kept away from the ones I press every day.

## Acceptance criteria

- [x] On the quote, job, invoice and client pages each action appears once. Of today's
      doubles, the header's copy stays: "Send again" in the header (not the Sent card),
      "Create invoice" in the Completed banner at the top (not the Invoices card) and
      "Schedule visit" in the header (not the Visits card, which says where it is).
- [x] "Void" is Destructive, like "Cancel job"; its dialog is unchanged.
- [x] "Cancel job" and "Void" are red items in a "More actions" menu, at 1280 and 360 px,
      including Void in the invoice builder while a sent invoice is being revised.
- [x] "Create invoice" on a completed job makes the draft straight away, with no confirmation
      and no dialog, whether or not it finishes the quote. How much of the quote's discount to
      apply now is asked on the draft, in its quote discount field. When the draft finishes the
      quote, the field says it applies the rest of the discount and takes off anything billed
      earlier as progress.
- [x] Office roles keep these actions; technicians still don't see them.
- [x] A design-system check fails when a page shows the same action twice.

## Out of scope

- Which action is a quote's Primary (PLT-14 Decisions; QTE-11 asks about sent quotes).

## Decisions

- "Cancel job" and "Void" move into a "More actions" menu, as a red item; the dialog is
  unchanged (owner, 2026-12-19).
- "Void" is Destructive, like "Cancel job" (owner, 2026-12-19).
- "Create invoice" on a completed job creates the draft straight away, with no confirmation.
  The discount note shows on the draft instead; 07-payments D6 is updated to match
  (owner, 2026-12-19).
- Of a doubled action (Send again, Create invoice, Schedule visit), the header's copy stays
  (owner, 2026-12-19). Except: while a quote's latest email bounced, Resend in its warning is the
  way to send again, and the header's Send again steps aside; the same for an invoice's Send again
  on its Sent card (owner, 2026-12-21).
- An invoice that doesn't finish the quote is also created straight away; "how much of the
  quote's discount to apply now" is asked on the draft instead of in a dialog. The draft's
  discount note sits with its quote discount field, which PLT-25 keeps visible
  (owner, 2026-12-19).
