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
today" asks you to book from the schedule without a button to do it. Make the next step clear
and today's work easier to reach. Triage:
[owner audit triage](../../audits/owner-ux-audit-triage.md) (D-1a to D-1d, D-2a, D-2b).

## User stories

- As a new owner, I want Home to tell me the one thing to do next.
- As a new owner, I want today's work easy to reach while I'm still setting up.

## Acceptance criteria

- [ ] The checklist marks the first step that isn't done as the next one, and that step stands
      out from the others with a green button (see Decisions).
- [ ] The checklist shows its progress and the next step; "All steps" opens the rest. Home's
      order stays: checklist, then today (see Decisions). Nothing is cut off at 360 px.
- [ ] Every step stays reachable under "All steps", with its done state and its action, as
      today (ACC-05).
- [ ] "Nothing booked today" offers a button to schedule a visit for members who can schedule,
      and only the text for those who can't.
- [ ] A technician's Home doesn't change.
- [ ] Hiding the checklist and the tour work as today (ACC-05, ACC-08), and the tour still
      finds the checklist.

## Out of scope

- New checklist steps.

## Decisions

- The checklist shows its progress plus the next step, and "All steps" opens the rest (owner,
  2026-12-19).
- The order stays: checklist, then today (owner, 2026-12-19).
- The next step's button is green, as the checklist card's own Primary. Home still has no page
  Primary (owner, 2026-12-19).

## Open questions

- Does the card's foot ("Send a test quote to yourself", "Preview a sample quote", "Archive
  test client") stay under the collapsed card, as in the mockup, or move inside "All steps"?
- While the tour offer shows, Home has two green buttons: "Take a 2-minute tour" and the next
  step's. Keep both, or make the tour's Secondary?
- "Schedule a visit" in "Nothing booked today": Secondary, as in the mockup? And where does it
  lead: the schedule (pick a slot), or the new visit form?
