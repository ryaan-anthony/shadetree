---
id: PAY-02
title: Send invoice & client invoice page
domain: payments
milestone: M4
depends_on: [PAY-01, QTE-02, PLT-12, NTF-01]
---
# PAY-02 · Send invoice & client invoice page

> Requirements: [07-payments](../../plans/07-payments.md) R6, R7

## Summary

Deliver invoices the same way quotes are delivered: a branded email with a button and a PDF, or a
link to copy, opening a clean client page that shows what's owed and — once online payments are
connected — lets the client pay.

## User stories

- As an owner, I want to email an invoice the moment the job is done so that I get paid sooner.
- As a client, I want to see what I owe, what I've paid, and when it's due.
- As a property manager, I want the invoice PDF for my records.

## Acceptance criteria

- [x] From a draft, Owners/Admins send by email (recipient, CC, subject, personal message
      editable) or copy link; sending freezes the revision and sets status Sent (records who,
      when, channel). Sending requires a confirmed account.
- [x] The email uses the business-branded layout with amount due, due date, a "View & pay" (or
      "View invoice") button and the PDF attached.
- [x] The client invoice page shows business identity, invoice number and dates, client and
      property, line items, discounts, taxes, total, payments received, balance due, terms and a
      PDF download; a payment area is shown when PAY-03/PAY-04 are enabled. (The payment area
      itself comes with PAY-04.)
- [x] Paid and void invoices display clearly as such; the link keeps working after payment for
      record-keeping. (Links don't expire while unpaid; the year after payment is set once PAY-05
      records payments.)
- [x] The invoice PDF reuses the QTE-02 rendering approach and shows payments and balance.
- [x] Client views are recorded (first view notifies staff in-app via NTF-02 when available).
- [x] Bounced emails surface on the invoice. *As on quotes (QA #274, QTE-04): an "Email not
      delivered" warning with the reason and Resend, a badge in the list; the status stays.*
- [x] Tests cover send paths, page states, PDF content and link isolation.

## Out of scope

- Online payment (PAY-04). Overdue reminders, SMS delivery (backlog).

## Decisions

- #520: a sent invoice's page has **Copy client link**, as a sent quote's does (owner, 2026-12-01; QTE-04).
- Client link expiry for invoices: no expiry until paid, then a year after payment (PLT-12);
  recording the payment that settles an invoice gives its active links their end.
- #492: an optional "How clients can pay" setting in the owner's words, by the amount due, on the
  PDF and below any Pay button (owner, 2026-12-01). Blank without online payment, the page says to
  contact the business, and the send page prompts for it. #491 (QTE-05): staff views don't count.
- Sending needs a phone or an email on the business, as for quotes (owner, 2026-12-01; QTE-04,
  #519).
- #488 (owner, 2026-12-01): as on quotes (QTE-04), the invoice's "Message to client" starts the
  email's message on the send page, above the usual wording or a template, editable there.

## Implementation notes

- Part 1 (page and PDF): `client/invoices/_invoice` is the client page (also the staff
  preview); `client/invoices/_document` is the document, shared by the page and the PDF
  (`pdfs/invoice`), so the two can't drift. The line table (`client/documents/_lines`), the
  files section (`client/documents/_files`) and the PDF letterhead (`pdfs/_letterhead`) are
  shared with quotes. Files are served through the link (`Client::DocumentFilesController`,
  formerly the quote-only controller), so revoking a link cuts them off.
- The page leads with what's owed and when (overdue in red). The status on the document and
  the PDF comes from the status and balance only, so a stored PDF doesn't go stale when the
  due date passes. A sent invoice's PDF is stored and reused until its revision, status or
  amount paid changes.
- While a sent invoice is revised, its page says it's being updated, without the unfinished
  edits, and isn't counted as a view; the PDF and files aren't offered. Staff can discard the
  changes (back to exactly what was sent: lines, dates, terms, files and its PDF), and voiding
  a revising invoice discards them first, so a client never sees unfinished edits.
- A document's `client_link_expires_at` of nil now means its links don't expire (an unpaid
  invoice), including links staff reissue; documents without a policy still get 90 days.
- Part 2 (sending): `Admin::InvoiceSendsController` and `InvoiceSend` follow quotes' sending
  (QTE-04): the same form (`QuoteSendForm`), confirmed-sender check, suppression checks and
  limits (the business's hourly email cap, five emails per invoice a day). The first send of a
  draft or a revision marks it sent (who, when) and logs a "sent" event with the channel; an
  unpaid sent invoice can be sent again; paid and void ones can't. The email's button says
  "View invoice" until PAY-04 adds paying.
- A draft first sent after its issue date goes out issued today, due by its terms (a custom date
  keeps its distance), so it never arrives overdue; the send page says so. Revisions keep theirs.
- An email still queued when the invoice is revised or voided isn't sent: it's marked failed
  ("changed before the email went out") for staff to send again. Quotes do the same. Client
  emails are enqueued only after the send's transaction commits, and the hourly cap is one
  count for quote and invoice sends.
- The send history and delivery problems (a bounce) show on the invoice, as on quotes (`admin/sends/_history`).
- A client's first view notifies the office in-app (NTF-02 type `invoice_viewed`, email off
  by default, like quotes).
- The payment area arrives with PAY-03/PAY-04. Recording a payment by hand has no default method and ticks "Email a
  receipt" (PAY-05's decision, owner, 2026-11-22).
- #289: a first send of an invoice that comes to $0.00 (or less) asks first, as quotes do
  (QTE-04); the "invoice a completed job" automation leaves one as a draft. A $0.00 invoice can
  be sent by hand once confirmed (owner, 2026-11-22).
- #491: Pay stays on for staff so a card can be taken for the client over the phone (the banner
  says so).
