---
title: Turn an approved quote into a job
summary: What happens when your client approves, how to record an approval they gave you by phone, and how a job takes the work from quote to invoice.
category: schedule-jobs
topics: []
reviewed: 2026-12-21
screenshots:
  - name: job-page
    path: /admin/jobs/:job
    job: Tree removal (6 of 10)
  - name: job-picker
    path: /admin/quotes/:quote/job/new
    quote: Backyard trees and gutters
    region: "#job-picker"
---

A job is the work you've agreed to do. It holds what needs doing, its visits on the schedule, and
the invoices for it.

## When your client approves

When your client presses **Approve quote**, you're told, and the quote shows **Approved**, with who
approved it and when. If **Make a job when a quote is approved** is on in **Settings**, under
**Quotes, jobs & invoices**, the job is made for you, and it takes all the work on the quote. If it's off, open the quote
and press **Create job**.

The job is at the quote's property. If the quote has none and the client has more than one, no job
is made for you: press **Create job** and choose the **Property** first.

A quote that repeats, like weekly mowing, works differently: its visits are booked as jobs on their
own, one per visit. See [Repeat work on a schedule](repeat-work).

## They said yes by phone?

Open the quote and press **Mark approved**. It's there even if they asked for changes or
declined first, as long as the quote hasn't expired. Type **Who approved**, then press one of the
choices, like **By phone**, to fill in **How they approved** (add to it if you like, such as "on
Tuesday"), or type your own note. Press **Mark approved**. It's recorded with your name and
your note, and the quote shows **Approved**. If **Make a job when a quote is approved** is on, the
job is made too (unless it needs a property, see above).

Your choices are in **Settings**, **Workflow**, under **Recording an approval**: add, rename,
reorder or remove them. A new business starts with **By phone**, **In person** and **By email**.

## Split a quote's work among jobs

Press **Create job** on a quote and you choose what this job will do. Every service still to do
is checked, with how much of it is left, like "4 of 10 to do".

![Create a job: uncheck what this job won't do, or lower a quantity](job-picker)

1. Uncheck a service this job won't do.
2. To do only part of a service, lower its number. Six of ten trees this week, say.
3. Press **Create job**.

What you leave out stays to do. Press **Create job** again for the next job. If you ask for more
than is left, you're told which job already has it. The quote's **Progress** card lists its jobs
and, for each service, which jobs hold its work; each job says which quote it came from.

## Work through the job

![A job: schedule visits, see what your crew logged, press Complete when it's done](job-page)

- **Value** is what the job's invoices will bill, after its share of the quote's discount, to
  within a cent. When a quote is split into several jobs, their Values add up to the quote's total.
- **Schedule visit** books the work on the schedule. See
  [Book visits on the schedule](book-visits-on-the-schedule).
- **Add instructions** for the crew: what to bring, where to start. **Access notes** (gate codes and
  the like) come from the client's property.
- Your crew adds photos and notes on each visit from **My day**, and logs what they did under
  **The work**. Their totals show beside each item, and in **Work log**.
- **Add to-do work** takes more of the quote's work into the job.
- Need money up front? Before the work starts, **Take a deposit** under **Invoices** bills part of
  the quote ahead; it comes off the invoices for the work. See [Take a deposit](deposits).
- When your crew completes the last visit, you get an **All visits done** alert, and the job shows
  a banner with **Complete**. The job doesn't complete itself.
- When the work is done, press **Complete**. It asks how much of each item was done, starting from
  what the crew logged. Completing is final: work not done stays off this job. You can reopen it
  until it's invoiced. If your crew added something on site, give it a price here. Anything the
  quote doesn't have is listed under **Added during the work** and isn't billed until your client
  approves it in a change order (see [Change a quote after it's approved](change-orders)).
- Then **Create invoice**, in the banner that says the job is completed, bills what was done. See
  [Invoice finished work and record a payment](invoice-finished-work).

## Plans change

- **Complete** lists the job's visits that are still open. Visits under way, or dated today or
  earlier, are checked **Done**, even if nobody tapped Start. Later ones aren't checked, and are
  marked "Not needed: job completed". Change any of them before you press **Complete job**. The
  client isn't emailed about visits that weren't needed.
- **Cancel job**, in the **···** menu, stops a job the client no longer wants, with a reason. Its open visits are
  cancelled too. For a job from a quote, choose what happens to its work: **Rebook later** puts it
  back to do on the quote, and **Not going ahead** marks it as work that won't be done, with a note
  your client sees. See [Show your client how the work is going](quote-progress). You can **Reopen**
  a cancelled job later, unless its work went to another job or isn't going ahead.
- **Reopen** a completed job if you need to go back.
