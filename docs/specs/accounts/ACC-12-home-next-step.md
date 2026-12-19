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
      out from the others (see Open questions for how).
- [ ] Where today's work and the month's figures sit, and how tall the checklist is at 1280
      and 360 px, follow the Open questions. Whatever is chosen, nothing is cut off at 360 px.
- [ ] Every step stays reachable, with its done state and its action, as today (ACC-05).
- [ ] "Nothing booked today" offers a button to schedule a visit for members who can schedule,
      and only the text for those who can't.
- [ ] A technician's Home doesn't change.
- [ ] Hiding the checklist and the tour work as today (ACC-05, ACC-08), and the tour still
      finds the checklist.

## Out of scope

- New checklist steps.

## Open questions

- **(blocking)** Collapse the checklist to its progress and the next step, with "All steps"
  to open the rest? Or keep every step showing, with the next one marked?
- Keep Home's order (checklist, then today, from #289's implementation notes), or put today's
  visits first while setup is unfinished?
- Should the next step's button be a Primary? PLT-14 decided Home has no page-level Primary
  (owner, 2026-11-22), so this would be the checklist card's own, if at all.
