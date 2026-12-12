# 0034. A repeating job's series is anchored on the job and keeps a copy of its work

- **Status:** Accepted
- **Date:** 2026-12-12
- **Specs:** JOB-13, JOB-10, ACC-11

## Context

ADR 0032 gives each recurring quote a series that makes a job per occurrence from the quote's
lines. With Quotes off (ACC-11) there's no quote, but the owner decided (D1, #650) that a job agreed
by phone repeats the same way, with the "Your schedule" email as the client's record. Each
occurrence needs the work to copy, the client and where, and somewhere for the history a quote's
activity holds. The first job can be edited, and completing it can change its quantities (JOB-09).

## Options considered

1. **A hidden recurring quote behind the job form.** No new paths, but quote numbers and quote
   wording leak into a business that switched quotes off.
2. **Copy each occurrence from the first job as it is now.** No copy to keep, but an edit to the
   first visit (extra mulch, a done quantity) silently changes every later one.
3. **Anchor the series on the first job and keep a copy of its work when the series is set up.**

## Decision

Option 3. `job_series.quote_id` becomes optional, with `anchor_job_id` (unique) and a check that a
series has exactly one of them. The anchor is occurrence 1. `template` holds the first job's
title, notes, tax, discount, property, location and lines (as `JobLineItem::COPIED`); every later
occurrence is built from it, so the price agreed is the price of each visit until the series is
stopped and a new one set up (JOB-10's rule for a price change). `history` (jsonb) holds the
events a quote's activity would, without client email addresses. Everything else is ADR 0032's:
`make_due!`, skip, stop, missed dates, the nightly run, held-back visit emails and billing each
occurrence alone. Lock order: the series, then jobs (there's no quote to lock first).

## Consequences

- Erasing the client stops the series and empties its `template` and `history`.
- The Repeat card is offered with Quotes off only; series keep running if Quotes are turned on.
- **Cost:** none (two columns, same nightly job).
