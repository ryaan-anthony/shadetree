---
title: Take a deposit
summary: Take money up front on an approved quote or a job, and see how it comes off the invoices for the work.
category: invoices-payments
topics: [deposits]
reviewed: 2026-12-26
screenshots:
  - name: quote-deposits-card
    path: /admin/quotes/:quote
    quote: Cedar deck
    region: "#deposits"
  - name: client-quote-deposits
    path: /admin/quotes/:quote/preview
    quote: Cedar deck
    region: "#quote-progress"
---

Many jobs need money up front, for materials or to hold a date. A **deposit** is an invoice of its
own for an approved quote. Once your client pays it, it comes off their invoices for the work, so
they never pay twice.

## Take a deposit on a job without a quote

If you don't send quotes, take the deposit on the job:

1. Open the job before the work starts.
2. Under **Invoices**, press **Take a deposit**.
3. Type the deposit and choose **% of the job's total** (like **50**) or a dollar **amount**.
4. Press **Take a deposit**, then send the draft as you would any invoice. It's due on receipt.

It works like a quote's deposit: no tax is added, it can be at most what's left to bill on the
job, and once it's paid it comes off the job's invoice for the work. Only what your client has
paid comes off; the rest stays owed on the deposit. The job's **Invoices** card shows what's
paid, taken off and left. Once the work is under way, **Create progress invoice** takes its place.

## Take a deposit

1. Open the approved quote.
2. Press **Take a deposit** at the top of the page. Before any work has started it's beside the
   other buttons; once a job is under way it's still there, next to **Create progress invoice**.
3. Type the deposit and choose **% of the quote's total** (like **30**) or a dollar **amount**.
4. Press **Take a deposit**. A draft deposit invoice opens, with one line, "Deposit for Q-0004".
   It's due on receipt; change **Payment terms** on the draft if you agreed otherwise.
5. Send it, and record the payment, as you would any invoice.

No tax is added to a deposit: tax goes on the invoices for the work. It can be at most what's still
expected on the quote, minus deposits not yet taken off an invoice. You can take more than one. On a quote that
repeats, a percent is of one visit, and the most is what's still expected for the visits still to
come (with no end date, one visit's price). Each visit's invoice takes the deposit until it's used
up.

## How a deposit comes off the bill

When you invoice the work, from a job or from the quote, what's been paid of the deposit comes off
after tax: **Deposit applied from INV-0005 −$300.00**. Progress invoices don't take it. With more
than one deposit, the oldest is used first. A deposit bigger than the invoice covers all of it, and
the invoice is marked Paid when you send it; the rest comes off the next one.

Only what's been paid comes off. A deposit that isn't paid yet stays owed on its own invoice. If
you invoice the last of the work while a deposit is still unpaid, the invoice warns you: the work's
invoice already charges for everything, so don't collect the rest of the deposit. If nothing's been
paid of it, press **Void** to cancel it. If part of it is paid, press **Stop asking for the rest**:
what's paid still comes off, and the deposit no longer asks for the rest. You'll also find **Stop
asking for the rest** on the deposit itself once nothing is left to bill.

![The Deposits card on the quote](quote-deposits-card)

The **Deposits** card on the quote shows each deposit, what's been paid, what's been taken off
invoices, and what's left.

## What your client sees

Your client's quote page shows the deposits they've paid, what's been taken off their invoices, and
what's left. **Billed so far** and **Still expected** are for the work, before deposits.

![Your client's quote page with deposits](client-quote-deposits)

## If you refund a deposit

Refunds are made in your payment provider's dashboard, or the way you were paid. If a refund leaves
less paid than was already taken off invoices, those invoices stay as they are, and the deposit
isn't asked for again, even if you void one of those invoices. The quote shows **Deposit
over-applied**, and the next invoice for the work adds it back once, as **Deposit refunded**. On the
deposit, your client sees it as **Taken off your invoices, then refunded**, so its page adds up
(or **No longer asked for**, if you voided the invoice it came off).

Refunded more than was taken off? You say what the part that wasn't taken off was for, as with
[any refund](refunds): it was owed back, or they still owe it. If they do, and no invoice for the work is left for it to come off, press **Stop
asking for the rest** on the deposit.

Recorded a refund by mistake? Press **Change refund** under it, then **Cancel refund**.

If no invoice for the work is left to come, press **Take back** on the quote. It starts an invoice
for the amount, ready to send.

## Deposit money that isn't used

If the quote closes with deposit money no invoice used (some work didn't go ahead), the quote shows
**Unused deposit**. Refund it from your payment provider's dashboard, or the way you were paid.

While the last invoice for the work is still to send, it shows as **Deposit left** instead: that
invoice takes it off. If the deposit is more than the work left comes to, the quote says so before
you send that invoice. With $800 left and $300 of work to bill, it says **$500.00 of the deposit won't
be used**, and your client's page shows it as **Deposit not needed**. Unless you add work, refund it
once the last invoice is sent. A job without a quote says the same under **Invoices**.
