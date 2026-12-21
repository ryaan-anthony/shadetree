---
title: Change a quote after it's approved
summary: When the work changes, change the quote. Your client approves anything added or raised from their phone; a lower price applies straight away and they're told.
category: quotes
topics: [change_orders]
reviewed: 2026-12-21
screenshots:
  - name: change-order-builder
    path: /admin/quotes/:quote/changes/:change_order/edit
    quote: Backyard trees and gutters
    change_order: Backyard trees and gutters
  - name: change-order-client
    path: /admin/quotes/:quote/preview
    quote: Garden makeover
    region: "#change-order"
  - name: quote-changes-card
    path: /admin/quotes/:quote
    quote: Garden makeover
    region: "#change-orders"
---

Work changes once it starts. Your client wants two more trees taken down, or the fence needs less
paint than you thought. You don't need a new quote for that: change the one they approved.

- If the change **adds or raises** anything (a new item, more of something, a higher price, a
  smaller discount), your client approves it first, on the same page where they approved the quote.
  Until they do, the quote stays as it was.
- If it **only lowers** the quote (less of something, a lower price, a bigger discount), it applies
  straight away and your client gets an email with the old and the new total.

## Change the quote

1. Open the approved quote and press **Change quote**.
2. Change quantities, prices or discounts, or add a service or press **Add a line**. The changes save as
   you go, and **What changes** on the right sums them up.

![Change quote: the quote's items, ready to change, with what changes and the new total on the right](change-order-builder)

An item can't go lower than what's already booked in a job, done or billed. To drop work that's
still to do, use **Not going ahead** on the quote instead (see
[Show your client how the work is going](quote-progress)). The items your client approved keep
their names; you change how many and how much.

3. Write a short note under **Why it changed** if it helps. Your client sees it with the change.
4. Under the total (on a phone, in the bar at the bottom), press **Send to client** (when
   something was added or raised) or **Apply and tell the client** (when it only lowers the quote).

Sending works like sending a quote: email it, or get the link to text it yourself. A change order
doesn't count toward your plan's quotes. It's valid for your usual number of days from when you
send it, and only one can wait for an answer at a time.

## What your client sees

Your client opens the same link as their quote. At the top it says what changed, the total they've
approved so far and what the change proposes (like **Proposed +$240.00**), with **Approve change** and **Decline change**. To approve, they type their name and agree, as they
did for the quote. We keep their name, the time and exactly what they approved.

![The client's quote page: what changed, the approved total and what's proposed, and Approve change or Decline change](change-order-client)

Once they approve, the quote is updated at once. Their page lists every change since they
approved, like "Dec 4: Tree removal: 10 to 12, +$240.00, approved by Pat Lee". If they decline, or
don't answer in time, nothing changes. If billing has moved on since you sent it, so the change
can't apply as it is (say, it would now leave the quote worth less than what's billed), your client
is told it can't be approved right now, and you get a notification, **A change couldn't apply**,
saying why.

### When your client says yes on the phone

Normally only your client approves a change, from their quote page. If you'd rather record a yes
they gave you by phone, turn on **Staff can mark a change approved for the client** under
**Settings**, **Quotes, jobs & invoices**. Then a sent change order has **Mark approved**: type who
approved and how, and the change applies. It's recorded with your name and the note.

## Prices and work already done

A new price applies to work still to do and to jobs that aren't finished yet. Work that's already
completed or billed keeps the price it had. **What changes** says how much a new price reaches,
like "the new price is for 6 of 10; 4 done or billed keep the price they had". You can't change the
price of something that's all done or billed, or lower it below what's already billed for it.

So the quote itself (its PDF and items) shows the new prices, while the totals your client is
asked to approve, and the quote's **Approved** total on its progress card, count the done and
billed work at the price it kept. That way **Approved**, what's billed and what's **Still
expected** add up.

## Extra work your crew already did

Sometimes the crew does more than the quote has: 12 trees instead of 10, or a fence repair added
on site. Nothing extra is billed until your client approves it. That includes items you add
yourself with **Edit items** on a job from a quote.

- When the crew logs more than the quote has, or you complete a job with more done than the quote
  has, the job takes what the quote has, and a change order for the extra is drafted for you. The
  job page says so: check it and send it.
- On a job with items added on site or with **Edit items**, press **Ask the client to approve**
  on the job page. Completing the job drafts the change order for you too.
- Found something extra after the job was completed? On the job page, press **Ask the client to
  approve it**, and add what was done.

When your client approves, the extra is added to that job as done work if the job hasn't been
billed yet. If it has, the extra goes on its own invoice for that job, as a draft for you to check
and send. If they decline, nothing is billed for it.

Until your client approves it, an item the quote doesn't have isn't billed: **Create invoice**
leaves it out, the job's **Value** doesn't count it, and neither does what your client sees as
**Still expected**. An item that was declined, or whose change order expired or was withdrawn, is
only billed if you ask again and your client approves it. Under **Added during the work**, the job
page says where each added item stands.

If your client agreed by phone and your settings allow it, open the sent change order and record
their approval. A service marked **Billed as used** that the quote shows is already approved at the
quote's price, so it's billed as used without a change order (see
[Add your services and prices](add-services-and-prices)). Jobs without a quote bill what they have.

## Keep track of changes

The quote's page lists every change under **Changes**: what it changed, where it stands, and who
approved it. The version before each change is kept under **Revisions**, and the quotes list shows
**Change order sent** while one waits for an answer.

![Changes on the quote: each change, its status and how much it adds](quote-changes-card)

## Quote the rest

If a job was finished with less done than it booked, the quote's **Changes** card offers **Quote
the rest**. It starts a new draft quote with what's left, at the same prices, for you to check and
send. Someone on your team who quotes their own requests can do the same from their visit.
