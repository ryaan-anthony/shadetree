---
id: JOB-02
title: Schedule visits
domain: jobs
milestone: M3
depends_on: [JOB-01, ACC-04, CAT-06]
---
# JOB-02 · Schedule visits

> Requirements: [06-jobs](../../plans/06-jobs.md) R5, R6, R7

## Summary

A job happens through one or more visits: a date, a time or arrival window, and the team
members who will be there. Scheduling must be quick, flexible about how businesses actually
work (windows, "anytime"), and helpful about conflicts without being bossy.

## User stories

- As an owner, I want to schedule a job for Tuesday between 9 and 11 with Maria so that the
  client and Maria both know when.
- As an admin, I want to move a visit when it rains without re-entering anything.
- As an owner, I want a warning if I'm double-booking someone or scheduling on a holiday.

## Acceptance criteria

- [x] Owners/Admins add visits to a job with: date; a start time, an arrival window, or
      "anytime"; estimated duration (defaulted from catalog items/industry); assigned members
      (zero or more, any role); optional visit-specific instructions.
      *Arrival is a window, a start time, or anytime; the duration starts from the job's catalog services, else the industry default, else an hour.*
- [x] Visits can be rescheduled, reassigned and cancelled (with optional reason); each change is
      recorded with who/when.
      *Shown as each visit's history on the job page; cancelled visits can be restored. Change visit has
      **Cancel this visit**, the same box as the job page's menu (#518).*
- [x] Several of a job's open visits can be marked done at once (#518).
      *With two or more open, each has a tick box and the list ends with **Mark done** (one confirm,
      enabled once something is ticked); each is completed as **Mark completed** does, all or none.
      One finished meanwhile is skipped and the notice says so ("2 visits marked done. 1 was already done or cancelled.").*
- [x] Non-blocking warnings appear when a visit is outside business hours, on a closure
      (CAT-06), or overlaps another visit for an assigned member.
      *Shown on the form before booking or moving a visit, with "Schedule anyway". A visit runs from its start to its latest arrival plus the duration; "anytime" visits are checked against the day. For the hours, a window needs to fit only up to its latest arrival or its earliest finish, whichever is later, so a window ending at closing doesn't warn (#654).*
- [x] A visit whose time has already passed, or whose date is more than 2 years away or ago, warns
      the same way, with "Schedule anyway" (#502; warn, not refuse: owner, 2026-12-01).
      *"That time has passed." (a start time 15 minutes after it; a window, once its latest arrival
      has; "That day has passed." for anytime, on the visit's own clock), and "That's more than 2
      years away (ago). Check the year." Only when a visit is booked or its day or clock times change,
      so changing who went on a past visit doesn't warn, even after a time zone change. Until hours
      are set, the form says "Your hours aren't set, so closed days can't be checked." with **Set
      hours** for people who can change settings, else "Ask an owner or admin to set them." The
      staging email-log check for "visit booked" emails (#502 item 3) was waived (owner, 2026-12-01).*
- [x] Visits have statuses Scheduled, In progress, Completed, Cancelled; job status updates
      accordingly (JOB-01).
      *A job with a visit under way, or work done and more to come, is In progress; visits booked and none done is Scheduled; nothing booked is Unscheduled. Completing a job finishes a visit under way and cancels ones not started; cancelling a job cancels its open visits.*
- [x] Assigned members are notified of assignment and changes (in-app/email via NTF-02 when
      available; feature works without it).
      *Through NTF-02: put on a visit, moved or updated, taken off, cancelled. Several days booked at once are one notification.*
- [x] Times are entered and shown in the business time zone (PLT-08).
      *A time zone change keeps booked visits' clock times on the same date (owner, 2026-12-01):
      10 pm stays 10 pm in the new zone, for the business and for each location (CAT-07).*
- [x] Scheduling a visit is possible directly from the job page and from the "unscheduled" list.
- [x] Tests cover windows, warnings, DST, reassignment, roles and tenancy.

## Out of scope

- Calendar views and drag-to-reschedule (JOB-03). Client notifications (JOB-05).
- Recurring visits, member availability, travel time (backlog).

## Open questions

- ~~Multi-day visits (a 3-day painting job): one visit spanning days or one visit per day?~~
  *Decided: staff pick a date range (Wed–Fri) or separate dates (Thu, Fri, Mon) when scheduling,
  and each date becomes its own visit.*

## Implementation notes

- Owner, 2026-12-01: a business's or location's new time zone rewrites the stored times of open
  visits and request follow-ups (any date: a past one not yet completed or cancelled is still to be
  done or recorded) from their date and clock times, in one UPDATE per table (`ClockTimes`);
  completed and cancelled ones keep the moment they happened. A window a spring-forward would close
  keeps its length. Nothing is recorded and no one is emailed; what the client was told is re-read
  on its own date, so it stays current (JOB-05's reminder still goes) and a change waiting to be
  sent stays one. lock_version moves, so a form opened before is stale. Separately, a save that leaves the day, timing and clock times as
  they were keeps the stored times exactly, as a safety net (`ArrivalTiming#times_unchanged?`).
  The #502 past and far-off warnings use the same test for "its time changed".
- #289: when exactly one active member works visits (`Business#sole_member_who_can`), "Who's
  going" starts with them ticked and says why. An owner plus an office admin who both can work
  visits pre-ticks nobody, until default assignees arrive (#284). The date stays the browser's own
  field: typed dates work and its picker is reachable (a system test checks both, in the
  browser's locale), so no custom date control was added.
- #518: people invited but not yet joined can't be put on a visit (a visit's crew are accounts).
  While invitations for people who'd work visits are waiting, "Who's going" says so, beside the
  #289 line when that shows: "2 people you invited haven't joined yet. You can book them once they
  accept." On Change visit, the form's way out reads "Back to the job", apart from **Cancel this visit**.

## Decisions

- #518: several visits are finished with tick boxes on the job's visit list and one **Mark done**
  (owner, 2026-12-01).