---
title: Invoice finished work and record a payment
summary: Bill finished work, send the invoice, record cash and check payments, and fix or take tax off an invoice.
category: invoices-payments
topics: [invoices]
reviewed: 2027-01-01
screenshots:
  - name: invoice-draft
    path: /admin/invoices/:invoice/edit
    invoice: INV-0002
  - name: invoice-sent
    path: /admin/invoices/:invoice
    invoice: INV-0003
  - name: record-a-payment
    path: /admin/invoices/:invoice/payments/new
    invoice: INV-0003
---

Make the invoice from the job, so its lines and prices come across. Then send it, and record
what you're paid.

## Make the invoice

1. Open the finished job and press **Create invoice** in the banner at the top. It bills what was done: the amounts you
   confirmed when you completed the job, and anything added on site. If a teammate added a service
   on site at its usual price, the job lists it under **Added during the work**, so
   check it first. On a job from a quote, anything the quote doesn't have is only billed once
   your client approves it in a change order, unless the quote shows it as used. (Or press **New invoice**
   on **Invoices**, or on the client's page, to start one from scratch.)
   On an approved quote, **Create invoice** bills the unbilled work of every finished job in one
   invoice. A quote with no job can be billed straight away, beside **Create job**.
2. The invoice opens as a draft. Change anything you need: it saves as you go, just like a quote.
   Work is billed once, so a second invoice never bills the same work again. To bill again, void
   the first invoice.
   **PO / reference** starts as the job's (or the quote's), if it has one. Change it if your
   client gave you a new one for this bill.
   If the quote has a discount, you're asked how much of it to take on this invoice. See
   [Progress invoices and the quote discount](progress-invoices).
3. Press **Preview as client** to see it as your client will.

![A draft invoice: check the lines and tax, press Preview as client, then Send invoice](invoice-draft)

Not finished yet? You can bill part of the work first with a progress invoice. See
[Progress invoices and the quote discount](progress-invoices).

## Take tax off one invoice

On the draft, uncheck **Taxed** on the lines that shouldn't have tax, or uncheck the rate under
**Tax** in the totals. This changes only this invoice; your tax settings stay as they are.

## Send it

Every line needs a name first: if one has none, you're taken back to the draft, which marks it.
Press **Send invoice**, under the total. As with a quote, you can **Email it** (your message, a
button to the invoice and the PDF), **Text** it from your own phone, or **Get the link** to send yourself. The message starts with
the invoice's **Message to client**, if it has one. The due date comes from **Days to pay,
after it's issued** in **Settings**; change it for one invoice under **Payment terms** on the
draft. As with quotes, your business phone or email needs to be in **Settings** first.

If you take card payments, your client can pay online from the invoice. You'll see the payment on
the invoice when it arrives. Without them, the send page asks you to fill in **How clients can
pay** in **Settings**, so the invoice says how to pay you: see
[What your client sees on an invoice](what-clients-see-on-an-invoice).

## Record a payment

When you're paid by cash, check, card on your own reader, a payment app or bank transfer:

![A sent invoice: press Record payment when you're paid by cash, check or transfer](invoice-sent)

1. Open the invoice and press **Record payment**. Paid on the spot, before you've sent it? On the
   draft, press **Record a payment** at the top. Recording it also marks the invoice
   as sent.
2. Enter the **Amount** and the **Date received**.
3. Choose **How they paid**: **Cash**, **Check**, **Card (in person)**, the payment app they
   used, **Bank transfer** or **Other**.
4. Add a **Reference**, like the check number, if you like.
5. Leave **Email a receipt** checked to send your client what was received and what's left to pay.
6. Press **Record payment**.

![Record a payment: enter the amount, date received and how they paid, keep Email a receipt checked, then press Record payment](record-a-payment)

The invoice's **Balance** goes down. When it reaches zero, the invoice is **Paid**.

## Made a mistake?

- **Revise** reopens a sent invoice as a draft to correct. Until you send the new version, your
  client's link says the invoice is being updated. Press **Send revision** when it's right.
- **Void**, in the **···** menu, cancels an invoice that shouldn't exist, with a reason. An invoice with payments can't
  be voided or have its items changed. To change one, first press **Edit payment** under the
  payment to change or delete it, or issue a new invoice for the difference. Your client's page
  shows a deleted payment as removed, and if they'd been emailed a receipt for it, they're told.
- To text a sent invoice's link again, press **Copy client link** on the invoice.
