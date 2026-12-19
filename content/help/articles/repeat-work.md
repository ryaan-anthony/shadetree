---
title: Repeat work on a schedule
summary: Make a quote or a job repeat, like weekly mowing or monthly pest control, so each visit becomes its own job and invoice.
category: quotes
topics: [repeat_work]
reviewed: 2026-12-19
screenshots:
  - name: quote-repeat-card
    path: /admin/quotes/:quote/edit
    quote: Weekly mowing
    region: "#quote-repeat-card"
  - name: quote-series-card
    path: /admin/quotes/:quote
    quote: Monthly lawn treatment
    region: "#series"
  - name: client-quote-schedule
    path: /admin/quotes/:quote/preview
    quote: Monthly lawn treatment
    region: "#quote-series"
  - name: job-repeat-card
    path: /admin/jobs/new
    scenario: quotes_off
    region: "#job-repeat-card"
---

Some work is the same visit again and again: weekly mowing, monthly pest control, a pool cleaned
every two weeks. Make the quote repeat, and your client approves it once. Shadetree then books
each visit as its own job and you bill each one when it's done.

If you've switched quotes off, make the job repeat instead: see
[Repeat a job without a quote](#repeat-a-job-without-a-quote).

## Make a quote repeat

![The Repeat card in the quote builder, set to weekly with a morning window](quote-repeat-card)

1. Build the quote as usual, with the price of **one visit**.
2. In the **Repeat** card, check **Repeat this work**.
3. Choose **How often**: Weekly, Every 2 weeks, Monthly, or Every few months (type how many).
4. Choose the **First visit** date.
5. Choose when it **Ends**: after a number of visits, on a date, or when you stop it. However it
   ends, a schedule holds at most 520 visits (ten years of weekly ones).
6. Choose the **Arrival at each visit** and **Who's going**. If you're the only one on your team
   who works visits, you're already checked. You can change any visit later.
7. Check the line at the bottom of the card. It's what your client sees, like "Monthly from Jan 5,
   12 times; $85.00 each".
8. Send the quote.

If no one is checked under **Who's going**, the card, the send page and the quote's page say "No
one is assigned to these visits". Visits with no one on them show on no one's day, so Home and
the **Schedule** count them until you assign each one.

A monthly visit on the 31st happens on the last day of shorter months. Any fixed discount comes off
every visit in full.

## What happens when your client approves

- Shadetree books the visits for the next 60 days, plus the next one if it's further away. Each is
  its own job, called something like "Weekly mowing (3 of 12)". More are booked each night as the
  dates come closer.
- Your client gets one **Your schedule** email listing the coming dates, not an email per visit.
  It goes only if **Visit booked** emails are on in **Settings**. After that they get your usual
  visit emails: when a visit moves or is cancelled, and the reminder the day before, if those are
  on.
- Each visit's job works like any other: move or cancel its visit, and your crew logs their work
  on it.
- When a visit is done, complete its job and create its invoice from the job. Each visit is billed
  on its own.

A repeating quote doesn't make a job straight away, even if you have jobs made automatically when
a quote is approved: the visits come from the schedule.

## See where it stands

![The Visits card: each visit booked, not booked yet or skipped, and the money so far](quote-series-card)

The quote's page lists every visit: done, visit done (the job isn't completed yet), booked, not
booked yet, skipped, cancelled or missed. Below that is
what was approved, what's been billed and what's still expected, the same figures your client
sees.

To skip one visit, press **Skip** beside it. If it's already booked, its job is cancelled and your
client hears about it as usual. A visit that's done can't be skipped.

To end the schedule, press **Stop visits** and choose the **Last visit date**: today or later, and
not before a visit that's already done. Visits on that date still happen. No more are booked after
it, and booked visits after it that haven't started are cancelled. The quote closes once the last
visit is done. A skipped or cancelled visit's job can't be reopened.

To change the price or how often, send a new quote, then stop this one on the day the new one
starts.

If you archive the client, no new visits are booked while they're archived. The quote's page says
which dates are left. Dates that pass meanwhile are marked missed. Archiving the quote itself only
hides it from your lists: its visits carry on, so use **Stop visits** to end them.

If visits can't be booked one night (say the client's property was removed), you're told once and
the **Visits** card says why. They're booked as soon as it's fixed.

Your client can't approve a repeating quote once its first visit's date has passed. Revise it with
new dates and send it again.

## What your client sees

![Your schedule on the client's quote page: the next visit, how many are done, and what's been billed](client-quote-schedule)

The quote email says how often the work repeats and the price of each visit. When they approve,
they see the price of each visit and, if the visits end, what they all come to ("4 × $85.00 =
$340.00"). Once they've approved, their page and email say when the first visit is booked.

Their quote page shows the schedule, the next visit, how many visits are done, what's been billed
and what's still expected. Their PDF shows how often the work repeats and the price of each visit.

## Repeat a job without a quote

If you don't send quotes (**Settings** → **How you work**), you agree the work with your client,
say by phone, and the job repeats instead.

![The Repeat card on New job: check Repeat this work to set how often](job-repeat-card)

1. Press **New job**, choose the client and add the work for **one visit**, with its price.
2. In the **Repeat** card, check **Repeat this work**.
3. Choose **How often**, the **First visit**, when it **Ends**, the **Arrival at each visit** and
   **Who's going**, as for a quote above.
4. Press **Create job**.

A job you made from a request, or any job with nothing booked yet, has a **Repeat** button on its
page. It opens the same card.

The job you made is the first visit. Shadetree books the visits for the next 60 days, each as its
own job with the same work and price, and more each night. Changing the first job later doesn't
change the visits still to come.

Your client gets one **Your schedule** email with how often, the price of each visit and the coming
dates. It's their record of what you agreed, so check the price before you press **Create job**.
It goes only if **Visit booked** emails are on in **Settings**.

The first job's page has the **Visits** card, with **Skip** and **Stop visits** as above. Every
other visit's job links to it. To change the price or how often, stop the visits and repeat a new
job. Turning quotes back on doesn't change visits that are already repeating.

## Related

- [Show your client how the work is going](quote-progress)
- [Turn a quote into a job](turn-a-quote-into-a-job)
