---
title: Progress invoices and the quote discount
summary: Bill part of a job before it's finished, share a quote's discount across invoices, and what to do when you've billed too much.
category: invoices-payments
topics: [progress_billing]
reviewed: 2026-12-26
screenshots:
  - name: progress-summary
    path: /admin/quotes/:quote
    quote: Roof replacement
    region: "#quote-progress"
  - name: final-invoice-credit
    path: /admin/invoices/:invoice/edit
    invoice: INV-0007
  - name: progress-client-summary
    path: /admin/invoices/:invoice/preview
    invoice: INV-0006
    region: "#invoice-progress-summary"
---

Some jobs are big enough that you want paid before they're done. A **progress invoice** bills part
of the work early. When you invoice the finished work, what the client already paid is taken off.
For money up front before any work starts, see [Take a deposit](deposits) instead.

## Bill part of the work early

1. Open the job (or the quote) before the work is done.
2. Press **Create progress invoice**. On a job it's under **Invoices**; on a quote it's at the top,
   beside the other buttons. Both appear once a job is under way; before that, they offer **Take a
   deposit** instead.
3. Type how much of what's left to bill in **Bill this much of what's left**, like **30** for 30%.
   The box starts empty, so you always choose; type **100** for everything that's left.
4. Press **Create progress invoice**. The invoice opens as a draft, each line at that share of
   what's left: 30% of 10 trees starts at 3 trees. If that would charge more than 30% of what's
   left (the quote's discount still to come, or progress you billed before), the price is
   lowered to fit. Change any amount you like, such as half of the roof.
   **Qty** on each line counts units of that line, not a percent: 0.5 on a line of 1 roof bills
   half the roof. To bill a share of everything that's left, use **Bill this much of what's
   left** when you create the invoice.
5. Send it as you would any invoice.

You can't bill more of a line than is left. A progress invoice that comes to $0.00 can't be sent.

A progress invoice made before any work has started (nothing under way and nothing billed yet) is
money up front, so your client sees it as a **Deposit invoice**, due on receipt. It still comes
off the final invoice like any progress invoice.

Deposits only come off invoices for the finished work, not progress invoices. Once a deposit is
paid, the progress window says how much to bill at most: what's still expected, minus deposits
not yet taken off an invoice. Bill more and some of the deposit has nothing left to come off, so you'd refund it.

A progress invoice only bills the work on the job or quote, so you can't add other items to it.
Once a line has been billed, even as progress, you can't remove it from the job, or lower it
below what you've billed. Void the invoice first, or delete it if it's still a draft.

## What your client sees

Every progress invoice tells your client how far along the billing is: the quote's total, what
you billed before, this invoice, anything billed since, **Billed so far** and what's **Left to
bill**, with the share billed so far. It's on their invoice page and in the PDF. If the work
changed since the quote (items added on site, a different tax, work not going ahead or done short),
a **Changes since the quote** row and the **Total for the work** show it, so the numbers add up. A
discount you gave on an invoice yourself shows as **Extra discount on invoices**, and progress
billed for work that won't be done as **Over-billed** (or **Owed back to you**).

These are the same figures as on the client's quote page: **Billed so far** is the same amount, and
**Left to bill** is its **Still expected**. See
[Show your client how the work is going](quote-progress).

![A progress invoice shows the client the quote's total, what was billed before, this invoice and what's left to bill](progress-client-summary)

If the quote has a discount, a progress invoice's prices are lower than the quote's: they leave
out the client's share of the discount, so your client is never charged it. The invoice says
"These prices include your share of the quote's discount." The discount itself shows as its own
row on a later invoice.

## When the job costs more than the quote

You can change a job's items under **Edit items**, or your crew can add work on site. Those
changes alone don't ask your client. When the job comes to more than the quote they approved, the
job and its invoices show a notice with the difference. Ask your client with a change order: for
work added on site, press **Ask the client to approve** on the job; for a higher price, press
**Change quote** and raise it there. Once they approve, the extra is on their quote and the notice
goes (see [Change a quote after it's approved](change-orders)). Once it's billed, the notice says
so.

- An item you add is billed like any other work, on a progress invoice or the final one.
- If you raise the price of an item from the quote, a progress invoice still bills it at the
  quote's price. The rest is billed on the final invoice.

## Share the quote's discount

A quote's discount is shared across all its invoices, never taken twice. Whenever an invoice bills
part of a discounted quote, you're asked how much of the discount to take on this invoice. When
you create the invoice it's **Quote discount not applied yet**; on the draft, **Quote discount to
apply now**. A quote's progress invoice asks on its draft.

- It starts at **$0.00**, which means "later". What you don't use carries forward.
- **Apply all** takes everything that's left.
- Under the field, **Remaining unapplied quote discount** says what's left for later invoices,
  $0.00 once this draft takes all of it. You can still change the amount until you send it: type
  a smaller amount, or 0, to take the rest later (down to any minimum shown under the field).
- Sometimes there's a minimum, because the work that's left can't take much more. The page tells
  you.
- The last invoice that finishes the quote takes the rest, so your client always gets the whole
  discount. It also takes off what progress invoices billed, so it can come to very little, even
  $0.00, when progress already billed the rest.

Progress invoices leave the discount out of their prices, so it still shows as not applied yet
after you send one. That's expected: it comes off as its own row later.

A percent discount works the same way, in dollars.

## When you invoice the finished work

![The quote's page shows what you billed as progress; once the final invoice is sent, it shows how much was credited](progress-summary)

The final invoice takes off what the progress invoice billed, before tax. In your draft the row
reads **Billed earlier on INV-0006**. Your client sees it as **Credit from INV-0006**, and the
email it comes in says **Already billed: … on INV-0006** with the quote's total. The tax on that
work is taken off too, so tax is only charged once.

The credit is what the progress invoice billed, paid or not. If your client still owes part of
it, the row says so, like **Credit from INV-0006 (billed earlier; $535.00 of it still due)**.
Their invoice page and PDF also list the other invoices for the same work that aren't fully paid,
with a **Total still owed** line, and a payment receipt repeats that total. Void invoices aren't
listed.

![A final invoice draft: choose how much of the quote discount to take under Quote discount to apply now, and see what was billed earlier taken off the total](final-invoice-credit)

## If you billed too much

- **Progress on work not done** is progress that went past the work done. It's taken off a later invoice for the
  same quote when there's matching work left to take it off (work taxed the same way).
- **Owed to the client** is what's left when there's no later invoice to take it off. Shadetree
  credits nothing automatically, but tells you what to do: void an invoice your client hasn't paid,
  or refund them if they have. If a deposit paid for the work, billing it again puts the money back in
  the deposit, to refund from there. See [Give a refund, or fix a payment](refunds).

## Voiding

Void in the opposite order to how you sent. If a final invoice credits a progress invoice, void
the final invoice first, then the progress invoice. Shadetree tells you which to void first.
