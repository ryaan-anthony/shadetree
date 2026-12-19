---
title: Track time on a visit
summary: "Start and stop a timer from My day, type time you forgot, and bill hourly work on the hours actually spent, rounded the way you choose."
category: schedule-jobs
topics: [time_tracking]
reviewed: 2026-12-12
screenshots:
  - name: track-time-visit
    path: /admin/my-day/visits/:visit
    visit: Pruning by the hour
    as: technician
    region: "#visit-time"
  - name: track-time-job
    path: /admin/jobs/:job
    job: Pruning by the hour
    region: "#job-time"
  - name: track-time-settings
    path: /admin/business/edit?tab=documents
    region: "#time-tracking-settings"
---

Some work is priced by the hour, like pruning at $80 an hour. Your crew times it on the visit,
and the hours they track are what's billed. The office sees everyone's time on the job page.

This is time on client work only. It isn't a timesheet or payroll.

## Start and stop your timer

1. Open the visit in **My day**.
2. Press **Start visit**. **Start my timer too** is checked, so your timer starts with it. Or press
   **Start timer** under **Time** at any point.
3. When you're done, press **Stop timer**. **Complete visit** stops it too.

![Time on a visit: your timer counting, Stop timer, and the time you've tracked so far](track-time-visit)

Teammates on the visit start their own timers. You can have one timer running at a time:
starting one on another visit stops the first.

If the job has more than one item priced by the hour, choose which one under **Time for** before
you start.

Forgot to stop it? You get a reminder when the business's hours end, and it stops by itself at 12
hours, marked **Check this time**. Started with no signal? The timer keeps the time you tapped
Start and is marked **Recorded offline**.

## Add or fix your time

1. Under **Time**, press **Add time**, or **Edit** next to an entry.
2. Set the **Day**, when it **Started** and when it **Stopped**. The day starts as the day the
   visit was started, so time on a visit done ahead of its date goes on the day it was worked.
3. Press **Add time** or **Save changes**.

Each change is kept: **History** shows who changed it, when, and what it was before. **Remove this
time** takes it out, and it stays in the history.

Your crew see their own hours only, never prices or a teammate's time.

## How hours are billed

Each person's time on a visit is added up for each item priced by the hour, then rounded once.
With rounding to 15 minutes, 3h 41m is 3.75 hours. On an item priced by the hour, those hours are what was done on it, and
the invoice bills them at the item's rate.

The office sees each visit's time per person on the job page, and can add or change anyone's.

![The job's time: each person on each visit, tracked and rounded, with each entry's history](track-time-job)

Once an invoice bills the hours (or extra hours a client approved), their time is locked for
everyone. To change it, void the invoice (or delete a draft) first. While a change order with the
extra hours is waiting for your client, withdraw it before lowering the time.

Hours typed under **The work** before an item had tracked time aren't counted once it has: the
item bills its tracked time.

When you press **Complete** on the job, each item priced by the hour shows **Tracked** and
**Booked**, with a box for the hours. It starts at the tracked hours, or at what was booked when
nobody tracked any. If you change it, the difference is added as your time on the job's last
visit, so it shows under **Time** with its history. To bill less than was tracked, change the
time entries instead.

Before you invoice a completed job, it warns you if an item would bill 0 hours, or if a time is
marked **Check this time**. You can still create the invoice.

## Choose the rounding, and what happens past the estimate

Owners and admins choose these in **Settings** → **Quotes, jobs & invoices**, under **Jobs**.

![Time tracking settings: the rounding, and what happens when the time goes past the estimate](track-time-settings)

- **Round each person's time on a visit to**: the nearest minute, or 5, 6, 10, 15 or 30 minutes.
  It's per person, per visit, per hourly item.
- **When the time goes past the estimate**: the estimate is the hours booked on the job plus any
  the quote has left.
  - **Cap at the estimate** bills up to the estimate. The extra hours go to a
    [change order](change-orders) for your client to approve. On an item that isn't from a quote
    (a job made without one, or a repeating visit), there's no change order, so the extra hours
    **aren't billed**. The job page and **Complete** say so.
  - **Bill the actual hours** adds the extra hours to the job at the same rate, on a line of their
    own, when it's completed.

A change applies to time saved from then on. A job already completed keeps the choice it was
completed with.
