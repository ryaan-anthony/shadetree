---
title: Take a deposit
summary: Take money up front on an approved quote, and see how it comes off the invoices for the work.
category: invoices-payments
topics: [deposits]
reviewed: 2026-12-02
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

## Take a deposit

1. Open the approved quote.
2. Press **Take a deposit** at the top of the page. Before any work has started it's beside the
   other buttons; once a job is under way it's still there, next to **Create progress invoice**.
3. Type the deposit and choose **% of the quote's total** (like **30**) or a dollar **amount**.
4. Press **Take a deposit**. A draft deposit invoice opens, with one line, "Deposit for Q-0004".
5. Send it, and record the payment, as you would any invoice.

A deposit isn't taxed: tax is charged on the invoices for the work. It can be at most what's still
expected on the quote, less deposits not yet used. You can take more than one.

## How a deposit comes off the bill

When you invoice the work, from a job or from the quote, what's been paid of the deposit comes off
after tax: **Deposit applied from INV-0005 −$300.00**. Progress invoices don't take it. With more
than one deposit, the oldest is used first. A deposit bigger than the invoice covers all of it, and
the invoice is marked Paid when you send it; the rest comes off the next one.

Only what's been paid comes off. A deposit that isn't paid yet stays owed on its own invoice. If
you invoice the last of the work while a deposit is still unpaid, the invoice warns you and offers
to void the deposit: the work's invoice already charges for everything.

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
isn't asked for again. The quote shows **Deposit over-applied**, and the next invoice for the work
adds it back once, as **Deposit refunded**.

If no invoice for the work is left to come, press **Take back** on the quote. It starts an invoice
for the amount, ready to send.

## Deposit money that isn't used

If the quote closes with deposit money no invoice used (some work didn't go ahead), the quote shows
**Unused deposit**. Refund it from your payment provider's dashboard, or the way you were paid.
