---
id: JOB-03
title: Staff calendar
domain: jobs
milestone: M3
depends_on: [JOB-02]
---
# JOB-03 · Staff calendar

> Requirements: [06-jobs](../../plans/06-jobs.md) R8, R9

## Summary

Replace the whiteboard. Owners and admins see who is where, when — by day or week, for everyone
or one person — spot gaps, and move work around quickly, on a desktop or a phone.

## User stories

- As an owner, I want to see this week's visits for my whole crew so that I can balance the load.
- As an admin on desktop, I want to drag a visit to another day or person.
- As an owner on my phone, I want an agenda of today and tomorrow.

## Acceptance criteria

- [x] Day and week views show visits by time (start time or window; "anytime" visits in an
      all-day row) with client name, property area, job title and assignees; colored by
      assignee or status.
- [x] Filter by member (including "unassigned"); jump to today; navigate periods.
- [x] Off-hours and closures from CAT-06 are visually shaded.
- [x] An "unscheduled" panel lists jobs needing visits; scheduling from it is quick.
- [x] On desktop, visits can be dragged to a new time/day/member, with the same warnings as
      JOB-02 and undo; on mobile, a quick-edit sheet offers the same changes.
- [x] On mobile, the default view is an agenda list grouped by day.
- [x] Opening a visit shows its details and links to the job.
- [x] Everything done with a pointer can be done with the keyboard alone: booking a visit at a
      day and time, opening a visit, and moving it (WCAG 2.1.1).
- [x] The calendar loads quickly with 200 visits in a week for 10 members.
- [x] Technicians do not see the team calendar; they use their day view (JOB-04).
- [x] Tests cover filtering, rescheduling, warnings and tenancy (system tests for drag/quick-edit).

## Implementation notes

- Part 1 (the views, filters, shading, "Needs scheduling", the visit panel) is one PR; dragging,
  undo and the phone quick-edit sheet are part 2.
- A day for everyone is split into a column per person (and "Not assigned"), so a visit can be
  dragged from one person to another; a visit with two people shows in both columns, and moving
  it from one column changes only that person.
- Dragging is for a mouse. Phones, and keyboards anywhere, use **Move** in the visit's details:
  a sheet with the day, start and who's going. Both send the same request, so both get the
  JOB-02 warnings ("Move anyway") and a toast with **Undo** (which skips the warnings and puts
  the day, time and crew back, unless someone changed the visit since).
- Keyboard (QA #274): each empty hour from today on is a link named like "New visit, Tuesday,
  November 24, 9:00 AM" (with the person, in a day split by person). The slots are one tab stop
  (a roving tabindex at its column's place in the tab order: arrows move by hour and day or
  person, Home/End, Enter or Space opens), not 7 × 9 stops; without JavaScript each is its own
  stop. A slot (or the header's **New visit**) asks which open job (the first 200, saying so past
  that), then opens that job's visit form with the day, start time and person (only someone who
  does field work) filled in, on the job's own clock; booking it, or Cancel, comes back to the
  calendar as it was (view, person filter). Visits open with Enter or Space; the panel's heading
  gets focus, and its **Close** puts focus back on the visit or slot. After a booking, move or
  undo, focus is on that visit; after a Cancel, on the slot. Focus rings are drawn inside blocks
  so the scrolling grid can't clip them. Hour and "Anytime" labels are muted (4.5:1 or more).
- The heading names the page and the year ("Schedule: November 23 – 29, 2026"); the lede names
  the clock ("Times in Eastern Time (US & Canada)"). "Color by" is two pressed buttons in a GET
  form, so it works without JavaScript; "Not assigned" counts visits ("1 visit").
- Times snap to 15 minutes; a window keeps its length; an anytime visit moves between anytime
  rows only, and a timed one keeps a time.
- A window visit fills the grid from the window's start to its latest finish (window end plus
  duration), the same span the JOB-02 overlap warnings use.
- Visits that overlap share their day's width side by side; a short visit is drawn at least
  22 px tall so its text can be read. Where columns sit side by side (a week, a day split by
  person), at most three share it; the rest are a narrow "+2 more" block (one for each run of
  hidden visits that overlap) that opens that day (from a week) or that person's day (from a day
  by person), where there's room (#518). Someone who has left the team can't be filtered to, so
  their column isn't squeezed. Focus coming back to a hidden visit lands on its "+2 more".
- The grid's hours come from the weekly hours, so a closure at the start or end of a day is
  shaded on it. Short visits are drawn at least 22 px tall, and blocks that would touch sit side by side.
- Someone no longer on the team isn't a filter, and their visits are drawn in the neutral color.
- On phones the agenda comes first and this week's past days are folded into "Earlier this week".
- Measured: a week of 200 visits for 10 people renders in well under a second with 25 queries,
  cached ones included (test).
- #289: "Needs scheduling" says "No jobs are waiting for a visit". A week (or day) with nothing
  booked (no visits, no request follow-ups) links to the next thing booked after it, from today on,
  for the same people filter: "Next visit: Mon, Nov 23" or "Next follow-up: Wed, Nov 25" (JOB-07).

## Decisions

- #518: more than three visits at once in a column show as three and "+N more" (owner, 2026-12-01).
- #518: the cap stays at 3 visits side by side in every view (`ScheduleView::MAX_LANES = 3`), not 2
  in the week view (owner, 2026-12-01).

## Out of scope

- Month view, map view, route optimization, calendar feed export (backlog).

## Open questions

- Should Technicians be allowed a read-only team calendar? Recommend a business setting later.
