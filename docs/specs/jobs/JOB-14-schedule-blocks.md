---
id: JOB-14
title: "Schedule: blocks that show the work"
domain: jobs
milestone: M3
depends_on: [JOB-03]
---
# JOB-14 · Schedule: blocks that show the work

> Requirements: [06-jobs](../../plans/06-jobs.md) R21

## Summary

The owner UI/UX audit of 2026-12-19 found a visit with an 8–10 am arrival window and 3 hours of
work drawn from 8 am to 1 pm, while the crew list beside it says "3 h". The grid shows the
latest possible finish (JOB-03 chose that span because the overlap warnings use it), but
nothing on the block says which part is the window. Block titles are also cut to one line
("8–10 am Sa…"). Make a window visit's block read as a window plus the work, and let its
title be read. Triage: [owner audit triage](../../audits/owner-ux-audit-triage.md) (S-1a, S-1b).

## User stories

- As an owner, I want to see at a glance when a crew arrives and how long the work takes.

## Acceptance criteria

- [ ] A window visit's block draws the full span, with its arrival window shaded apart from
      its work (see Decisions), in the week and day views at 1280 px.
- [ ] Overlap warnings, dragging and the crew's hours stay as JOB-02 and JOB-03 define them.
- [ ] A block shows the time, the client and the job on up to two lines before cutting
      text, and the full text on hover and in the visit panel.
- [ ] Anytime and timed visits look as they do today.
- [ ] The phone agenda (360 px) is unchanged; it doesn't cut text today.
- [ ] Color isn't the only way the window shows, and the block's screen-reader text says
      the window and the length.

## Out of scope

- Changing how overlaps are found, or the crew's hours.
- Busy blocks and requests on the calendar (JOB-07, JOB-08).

## Decisions

- A window visit's block draws the full span (window start to window end plus the duration),
  with the arrival window shaded. The overlap warnings stay as they are (owner, 2026-12-19).

## Open questions

- Should a one-line legend ("Arrival window", "Work") sit above the grid, as in the mockup, or
  are the hatching, the hover text and the screen-reader text enough?
