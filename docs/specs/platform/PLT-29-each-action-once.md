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

- [ ] On the quote, job, invoice and client pages each action appears once. Of today's
      doubles, the header's copy stays: "Send again" in the header (not the Sent card),
      "Create invoice" in the Completed banner at the top (not the Invoices card) and
      "Schedule visit" in the header (not the Visits card, which says where it is).
- [ ] "Void" is Destructive, like "Cancel job"; its dialog is unchanged.
- [ ] "Cancel job" and "Void" are red items in a "More actions" menu, at 1280 and 360 px,
      including Void in the invoice builder while a sent invoice is being revised.
- [ ] "Create invoice" on a completed job makes the draft straight away, with no confirmation.
      When the draft finishes the quote, it says it applies the rest of the quote's discount
      and takes off anything billed earlier as progress.
- [ ] Office roles keep these actions; technicians still don't see them.
- [ ] A design-system check fails when a page shows the same action twice.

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
  (owner, 2026-12-19).

## Open questions

- When a completed job's invoice doesn't finish the quote (its work is split across jobs),
  "Create invoice" still asks how much of the quote's discount to apply now (PAY-08, owner,
  2026-11-23). Keep that question there, or make the draft straight away and ask on the draft,
  which already shows the range?
