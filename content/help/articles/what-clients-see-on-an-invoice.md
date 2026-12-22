---
title: What your client sees on an invoice
summary: The page your client opens from an invoice link, how they pay, and what it says once it's paid or cancelled.
category: invoices-payments
topics: []
reviewed: 2026-12-12
screenshots:
  - name: client-invoice-page
    path: /admin/invoices/:invoice/preview
    invoice: INV-0003
---

When you send an invoice, your client gets a link to its own page. They don't need an account or
an app. To see it as they will, press **View as client** on the invoice. (If you open your
client's own link while you're signed in, the page says so, and opening it isn't counted as a
view. **Pay** still works there, so you can take a card for your client over the phone.)

![The invoice as your client sees it: they check the items and the balance due, then pay online or another way, or download the PDF](client-invoice-page)

## What's on it

- Your logo, business name and contact details, with your address, in your brand color.
- **Invoice** and its number, who it's billed to under **Bill to** (with their billing address,
  if you checked one on the client), the **Property** the work is at, their **PO / reference** if
  the invoice has one, when it was **Issued** and when it's **Due**.
- The items, discounts, tax and total, and any **Terms**.
- **Amount due** at the top (it says **Balance due** once they've paid some): what's left to pay.
- **Download PDF** for their records.

## Paying online

If you take card payments, your client sees a **Pay** button with the balance, like "Pay $241.31".
If you let clients pay part of an invoice, they choose an **Amount to pay** and press **Pay now**. They pay on the card provider's secure
page, come back to **Thank you for your payment**, and you're told. See
[Take card payments online](take-card-payments).

## Paying another way

Tell clients how else they can pay, like "Check made out to Oakline Lawn & Landscape, or cash when
we visit":

1. Open **Settings**, then **Quotes, jobs & invoices**.
2. Under **Invoices**, write it in **How clients can pay**.
3. Press **Save documents**.

Every unpaid invoice shows it under **How to pay**, next to the amount due, in the email it comes
in, and on its PDF. If
you take card payments too, it's under the **Pay** button as **Other ways to pay**. Leave it blank
and, without card payments, the invoice asks your client to contact you to pay.

When they've paid, record it: see
[Invoice finished work and record a payment](invoice-finished-work).

## Later

- Past its due date, the page says **Overdue** and the date it was due.
- Once it's paid, it says **Paid in full. Thank you!**, and the invoice and its PDF no longer
  show a due date. An invoice paid on the spot never shows one.
- If you void it, it says the invoice was cancelled, so nothing is due, and how to contact you.
- If you revise it, the page says you're updating the invoice, and they'll get the new version at
  the same link. Once you send it, the page and email say "Updated invoice", with the new and old
  total when it changed.
- If you [refund them](refunds), it lists what they paid, what was refunded, and whether anything is
  due. While a card refund waits for you to say what it was for, they aren't asked to pay it.
- If you delete a payment, the page says a payment was removed. If your client had been emailed
  a receipt for it, they're emailed that it was removed, with what's left to pay.
- The invoice keeps your business details and your client's name and address as they were when
  you sent it, so later changes in Settings or to the client don't alter it.
