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
I-4a, I-4c).

## User stories

- As an owner, I want one place to do each thing, so I don't wonder whether two buttons differ.
- As an owner, I want the buttons that undo work kept away from the ones I press every day.

## Acceptance criteria

- [ ] On the quote, job, invoice and client pages each action appears once. Today's doubles
      are "Send again" (header and Sent card), "Create invoice" (banner and Invoices card) and
      "Schedule visit" (header and Visits card). Which copy stays follows the Open questions.
- [ ] "Void" looks the way the Open questions decide; its dialog is unchanged.
- [ ] "Cancel job" and "Void" sit where the Open questions decide, at 1280 and 360 px.
- [ ] Creating a finishing invoice from a completed job works as the Open questions decide.
- [ ] Office roles keep these actions; technicians still don't see them.
- [ ] A design-system check fails when a page shows the same action twice.

## Out of scope

- Which action is a quote's Primary (PLT-14 Decisions; QTE-11 asks about sent quotes).

## Open questions

- **(blocking)** Move "Cancel job" and "Void" into a "More actions" menu? PLT-14 kept only
  Archive and Delete in menus.
- If they stay in the header, should they be kept apart from the page's Primary?
- Should "Void" be Destructive, like "Cancel job"? PLT-14's list leaves it out.
- "Create invoice" on a completed job confirms first, though the draft can still be changed
  (07-payments D6 sets the wording). Keep the confirmation, or create the draft straight away
  and show the discount note on it?
- For each double, which copy stays: the header's or the card's? On a job with nothing booked,
  PLT-14 makes the header's "Schedule visit" the Primary.
