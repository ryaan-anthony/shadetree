# 0032. A recurring quote's series makes a job per occurrence ahead of time, each billed alone

- **Status:** Accepted
- **Date:** 2026-12-02
- **Specs:** JOB-10, QTE-09, PAY-06, PAY-08

## Context

JOB-10 lets a quote repeat (weekly mowing, monthly pest control): approved once, it produces a job
per occurrence from the same lines, each billed when it's completed. The owner chose to make jobs
for the next occurrence plus 60 days, nightly, and one "Your schedule" email instead of a "visit
booked" email per visit. JOB-09's claims cap a quote line's quantity across its jobs, which can't
hold when every occurrence takes the whole line. PAY-08 shares a quote's fixed discount over its
jobs' invoices and rounds tax on the quote's running total, both of which would make one
occurrence's invoice differ from the next.

## Options considered

1. **Store the occurrences up front** (a row per date): simple to list, but a series with no end
   has no last row, and a stop or skip rewrites rows.
2. **Work dates out from the rule; store only what happened** (jobs with `series_id` +
   `occurrence`, skipped and missed numbers on the series): nothing to keep in step; making a job
   is an insert the database refuses twice.

## Decision

Option 2. `job_series` (one per quote) holds the rule, the crew and arrival time, the skipped and
missed occurrence numbers, and the stop. `JobSeries#make_due!` takes the quote's lock, then the
series row, and makes the occurrences due that no job has (unique `jobs (series_id, occurrence)`),
on approval and nightly (`SeriesJobsJob`, each business under its tenant, one failure reported
and the rest going on). Occurrence n's date is worked out from the first date each time (a 31st is
the month's last day). Occurrences don't claim the quote's lines; each job copies them at full
quantities with every discount. Each occurrence's invoice reads its own job's billing
(`BillingLedger.for`): no shares, no running-total tax, so every occurrence bills the same.
QTE-09's figures for the series are `SeriesProgress`; the quote closes when the series ends.

## Consequences

- Lock order everywhere: the quote, the series, then jobs by id (JOB-09's, with the series second).
- Batch invoicing of several occurrences, deposits credited across occurrences (PAY-07) and
  changing a running series are later work; a price change is a new quote, the old one stopped.
- **Cost:** none (one nightly job; a few queries per running series).
