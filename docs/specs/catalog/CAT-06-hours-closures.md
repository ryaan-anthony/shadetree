---
id: CAT-06
title: Business hours & closures
domain: catalog
milestone: M3
depends_on: [CAT-01]
---
# CAT-06 · Business hours & closures

> Requirements: [03-catalog](../../plans/03-catalog.md) R15

## Summary

Scheduling needs to know when the business normally works and when it's closed. Capture weekly
hours and one-off closures simply, so the calendar can shade off-hours and warn about visits
scheduled on closed days, and so self-booking can build on it later.

## User stories

- As an owner, I want to set my normal working hours so that my calendar shows them.
- As an owner, I want to mark holidays and vacation so that nobody books work then.

## Acceptance criteria

- [x] Owners/Admins set, per weekday, closed or open with a start and end time (one range per
      day is enough at launch); a "weekdays 8–5" quick preset exists. *Settings → Hours. Until
      hours are set, every day counts as open, so nothing is shaded or warned about.*
- [x] Owners/Admins add, edit and remove closures: a date or date range, optional partial-day
      hours, and a reason. *A closure can also repeat every year (decided, see below).*
- [x] **Copy to weekdays** on Monday's row (shown even while it's closed) puts Monday's times, or
      8 am to 5 pm while Monday is closed, on Monday to Friday and ticks them open, until saved;
      Saturday and Sunday stay as they are (owner, 2026-12-01, #487). The first-run nudge is the "Your
      hours aren't set yet" banner and the setup checklist's "Set your hours" step (ACC-05).
- [x] Hours and closures are interpreted in the business's time zone.
- [x] A shared query answers "is the business open at this time/date?" for other features
      (JOB-02 warnings, JOB-03 shading, backlog self-booking). *`OpeningHours`: `open_at?`,
      `open_on?`, and `day(date)` with its open periods and closures.*
- [x] Optional: business hours display on client-facing pages (e.g. contact block).
- [x] The existing hours tab is replaced; its data (if any) is migrated or reset per PLT-07.
      *There was no hours tab or data left after PLT-07; Hours is a new settings tab.*
- [x] Tests cover overnight edge cases (rejected or supported, decided), DST and tenancy.
      *Overnight hours and closures are rejected.*

- [x] #584: saving a closure or hours that touch booked visits (scheduled, from today on) lists
      them first (count, dates, clients, and whether the client was already emailed that it's
      booked); saving again confirms. Nothing changes on its own. The Hours page then lists
      **Booked when you're closed**, each with **Move** and **Ask to reschedule** (one email
      asking the client to pick a new time; the owner chooses, visit by visit). Hours closed
      every day ask "Are you sure?" first. A time zone change (the business's or a location's,
      CAT-07) first lists exactly what it moves (open visits with a time, past unfinished ones
      too, and a count of request follow-ups), each at its time now and after; they keep their
      clock times (owner, 2026-12-01). Asking to reschedule counts against the hourly client
      email limit, sends once per minute per visit, and is skipped if the visit moved first.
      Defaults stay unset ("Set your hours" checklist step, #502).
- [x] #584: the public request form mentions an all-day closure under way or starting within 21
      days ("Closed Dec 24 – Jan 1 (Holidays)"), whether or not the form is on.

## Out of scope

- Per-member availability and time off (backlog with self-scheduling).
- Hours per location — CAT-07 extends these same settings per location.

## Open questions

- ~~Support split shifts (two ranges per day)?~~ *Decided: not at launch, one range per day.*
- ~~Recurring yearly closures?~~ *Decided: supported. A closure can repeat every year on the
  same dates (it can wrap the new year); holidays that move, like Thanksgiving, are re-added.*

## Decisions

- #589 (2026-12-02): hours start unset (no pre-ticked week, #502); the Schedule says so with
  **Set your hours** while they're unset.
