---
id: JOB-13
title: Repeat a job without a quote
domain: jobs
milestone: M5
depends_on: [ACC-11]
---
# JOB-13 · Repeat a job without a quote

> Requirements: [06-jobs](../../plans/06-jobs.md) R18, R20; [02-accounts](../../plans/02-accounts.md) R17

## Summary

With Quotes off (ACC-11), recurring work like weekly mowing or biweekly cleaning is agreed by phone,
and there's no quote to repeat (JOB-10). The job repeats instead: the same Repeat card, the same
occurrences, skips, stop and billing as a repeating quote, and the client's "Your schedule" email is
their record of what was agreed, with the price of each visit.

## User stories

- As an owner who doesn't quote, I want to set up weekly mowing once and have every visit booked.
- As a client, I want an email with my dates and what each visit costs.

## Acceptance criteria

- [ ] With Quotes off, New job has JOB-10's Repeat card (how often, first visit, end, arrival,
      who's going). A job made from a request, with nothing booked yet, gets it from its page.
      Office access only (technicians refused, tested).
- [ ] The job is the first visit; each later one is its own job with a copy of the first job's
      work as it was set up, made, skipped, stopped and billed per occurrence exactly as JOB-10.
      Changing or completing the first job doesn't change the visits still to come.
- [ ] The client gets one "Your schedule" email (JOB-10's rules) with how often, the price of each
      visit and the coming dates. It and what was held back are in the series' history.
- [ ] The first job's page shows the series (done, upcoming, skipped, missed) with Skip and Stop
      visits; each visit's job links to it.
- [ ] Turning Quotes back on doesn't change running series; BIL-02 counts each visit as JOB-10.
- [ ] Erasing the client stops the series and forgets its copy of the work. Another business's
      series are not found. Works at 360 px. Help: "Repeat work on a schedule".

## Out of scope

- Changing a running series (as JOB-10): stop it and set up a new repeating job.
- Deposits on jobs (#645); the client's quote page figures (QTE-09).
- A Repeat card on New job with Quotes on: the quote repeats there.

## Decisions

- D1 (owner, 2026-12-12, #650): yes, in M5. A series anchored on a job, the same Repeat card,
  the series with an optional quote; the "Your schedule" email is the client's record.
- The Repeat card shows only with Quotes off, on a job not from a quote and with nothing booked
  (chosen by Claude, 2026-12-12; owner to confirm).

## Implementation notes

- [ADR 0034](../../adr/0034-repeating-jobs-copy-the-first-job.md): `job_series.anchor_job_id`
  (or `quote_id`, exactly one), `template` (the first job's work), `history` (what a quote's
  activity holds; no client email addresses).
