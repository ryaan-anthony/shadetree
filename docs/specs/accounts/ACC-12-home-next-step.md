---
id: ACC-12
title: "Home for a new business: the next step first"
domain: accounts
milestone: M4
depends_on: [ACC-05, INS-01]
---
# ACC-12 · Home for a new business: the next step first

> Requirements: [02-accounts](../../plans/02-accounts.md) R18

## Summary

The owner UI/UX audit of 2026-12-19 found that a new business's Home is mostly setup. The tour
banner and the checklist fill the first screen (the checklist is 700 px tall at 1280 and 1,350
at 360). Below them, the month's figures and Today's visits start off-screen. The checklist
gives every step the same small button, so nothing says which one is next. And "Nothing booked
today" asks you to book from the schedule without a button to do it. #289 decided the order
(checklist, then today); this keeps that order and makes the checklist shorter and clearer.
Triage: [owner audit triage](../../audits/owner-ux-audit-triage.md) (D-1a to D-1c, D-2a, D-2b).

## User stories

- As a new owner, I want Home to tell me the one thing to do next.
- As a new owner, I want to see today's work without scrolling past setup.

## Acceptance criteria

- [ ] The checklist marks the first step that isn't done as the next one, and that step stands
      out from the others (see Open questions for how).
- [ ] With the checklist showing, the month's figures start on the first screen at 1280 px.
- [ ] At 360 px the checklist takes no more than one screen.
- [ ] Every step stays reachable, with its done state and its action, as today (ACC-05).
- [ ] "Nothing booked today" offers a button to schedule a visit for members who can schedule,
      and only the text for those who can't.
- [ ] A technician's Home doesn't change.
- [ ] Hiding the checklist and the tour work as today (ACC-05, ACC-08), and the tour still
      finds the checklist.

## Out of scope

- The order of Home's sections (#289: checklist, then today).
- New checklist steps.

## Open questions

- **(blocking)** Collapse the checklist to its progress and the next step, with "All steps"
  to open the rest? Or keep every step showing, with the next one marked?
- Should the next step's button be a Primary? PLT-14 decided Home has no page-level Primary
  (owner, 2026-11-22), so this would be the checklist card's own, if at all.
