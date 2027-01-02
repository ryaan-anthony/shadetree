---
title: Show your client how the work is going
summary: What your client sees on their quote page once the work starts, how to mark work that won't be done, and when a quote closes.
category: quotes
topics: []
reviewed: 2026-12-26
screenshots:
  - name: client-quote-progress
    path: /admin/quotes/:quote/preview
    quote: Garden makeover
    region: "#quote-progress"
  - name: quote-progress-card
    path: /admin/quotes/:quote
    quote: Garden makeover
    region: "#progress"
---

Once your client approves a quote, the link you sent them keeps working. Their quote page shows
where each service stands and what's been billed, so they don't have to call to ask.

## What your client sees

![Where things stand: each service's progress, then what's been approved, billed and is still expected](client-quote-progress)

Each service on the quote shows one of these, and the top says how many are done, not going ahead
and still to go:

- **To do**: not booked yet, or on an invoice you haven't sent.
- **Booked for** a day: the next visit of the job doing it.
- **Done** and the day it was finished. If your crew did less than the job booked, it says how
  much, like "Done: 5 of 6".
- **Billed**, with a link to the invoice. This shows only once you've sent the invoice, never while
  it's a draft. While you're revising a sent invoice, your client sees what it said when you sent it.
- **Not going ahead**, with your note.

When a service is split between jobs, each part shows its own number, like "6 Booked" and "4 To
do". Something billed early on a progress invoice shows "Billed $300.00 of $1,000.00". Anything
your crew added on site, or you typed on an invoice, is listed under **Added during the work**,
with what was billed for it.

Below that are the money totals, with tax:

- **Approved**: the quote's total.
- **Not going ahead** and **Done short of the quote**: work that won't be billed, if any.
- **Billed so far**: exactly what the invoices you've sent for this quote charged, progress
  invoices included. Drafts don't count until you send them.
- **Added during the work**: work your crew added on site, a job priced or taxed differently,
  and lines you typed on an invoice or priced higher there. It counts as soon as it's on the job,
  and it doesn't pay for work still to do. Over-billing isn't counted here: it has its own row. (If
  the changes bring the total down, it reads **Changes during the work**.)
- **Extra discount on invoices**: shown only when you took something off an invoice yourself (a
  discount on the invoice or one of its lines, a lower price, or a line with a minus price), so it
  isn't counted as still owed.
- **Over-billed**: what's billed past what the work comes to: progress on work that's now not
  going ahead or was done short, or a [refund](refunds) they owe again after you billed that work
  a second time. It's part of **Billed so far** but pays for no work, so it's added back here. Any
  part the work still to bill can take off is already out of **Still expected**, so it isn't
  shown.
- **Owed back to you**: over-billing that nothing left on the quote can take off. Refund it to your
  client yourself.
- **Refunded to you**: what you've [refunded](refunds) and said was owed back.
- **Still expected**: what your client will still be billed, worked out the way their invoices
  will be: what's left of the work, the quote's discount left, and less what progress invoices
  already charged for it. A progress invoice shows the same amount as **Left to bill**. While work
  is still going, it's an estimate that can move by a few cents when jobs are taxed differently,
  because each invoice works out where the quote's discount and tax land. Once everything's billed
  it's exactly $0.00.

Your client never sees job numbers, your reasons for cancelling, or internal notes. The quote's
PDF stays as it was approved.

To see the page as your client does, open the quote and press **View as client**.

## Mark work that won't be done

Your client decided to keep the old shed? Mark it **Not going ahead**.

![The quote's Progress card: each service's progress, with Not going ahead beside work still to do](quote-progress-card)

1. Open the quote. The **Progress** card lists each service, and under it the job its work is in
   and how far that job has got. The card's **Jobs** list links each job.
2. Press **Not going ahead** beside the service.
3. To drop only part of it, lower **How many**. Work already in a job stays there.
4. Type a **Note for the client** if you like, such as "You decided to wait until spring". They
   see it on their quote page, so keep anything private out of it. If the service already has a
   note, it's filled in: change it, or clear it for none.
5. Press **Mark not going ahead**.

If this is the last of the work and some of the quote's discount hasn't been given yet, the box says
how much is then owed to your client. It happens when you've billed the rest with the discount left
for a later invoice, and now there won't be one. It shows as **Owed to the client** on the quote.
Under it is what to do:

- If they haven't paid, void the invoice it names and bill again. The new one takes the discount. If
  you'd taken anything extra off the old one, take it off again.
- If they have, [refund it](refunds).
- If a deposit paid for the work, refund anything else they paid on its invoices, then void and bill
  again. The money goes back into the deposit, and you refund it from there.

It can go the other way too. If your invoices already gave more of the discount than the finished
work earned, the box says how much. Shadetree doesn't bill for it. If you want it back, add it to a
new invoice yourself.

That work can't be booked into a job, and the totals take it off what's still expected. No email
is sent: let your client know yourself.

Changed your mind? Press **Undo** beside the service. It's back to do, and the note comes off
their page.

## Cancelling a job

When you press **Cancel job** on a job from a quote, you choose what happens to its work:

- **Rebook later** (the usual choice) puts it back to do on the quote, ready for another job.
- **Not going ahead** marks it as work that won't be done. A **Note for the client** box appears
  for an optional note they'll see, and it says so here too if that leaves some of the discount
  owed to them.

The reason you type for cancelling stays with your team.

## When a quote closes

The quote page and the quote list show how far along the work is, like "2 of 3 done". The list's
**Partly done** tab shows approved quotes with some work finished.

Once every service is done or not going ahead, the quote shows **Closed** and moves to the
**Closed** tab. Work you bill straight from the quote, without a job, counts as done once you send
the invoice. Your client's page says the work is finished. You can still press **Create invoice**
for finished work that isn't billed yet.

The quote goes back to **Approved** if you reopen a completed job, press **Undo** on work that
isn't going ahead, or void an invoice that billed the quote's work directly.
