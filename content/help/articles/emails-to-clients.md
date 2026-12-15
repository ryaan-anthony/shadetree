---
title: Choose the emails your clients get
summary: Read every email Shadetree sends your clients, choose the visit emails, add your own wording, and let automations follow up for you.
category: settings-team
topics: []
reviewed: 2026-12-15
screenshots:
  - name: emails-to-clients
    path: /admin/messages
  - name: automations
    path: /admin/automations
---

Every email to a client comes from your business, with your name and colors. Replies come to you.

Each email ends with "Sent using Shadetree" and a **Report this email** link, and each page your
client opens has **Report this page**. Your client can use it to tell Shadetree if something looks
wrong, like an email pretending to be their bank. Reports go to Shadetree's team, not to you.

## Limits for new accounts

For your first 14 days, unless you're on a paid plan, you can email clients 20 times a day. That
counts every email to a client: quotes, invoices, visit emails, receipts and automations. An email
over the limit isn't lost: it shows **Goes out tomorrow**, and it goes the next day. Any email can
copy in up to 3 other people (**CC**).

Now and then Shadetree checks an account's emails before they go, for example after a change of
business name. A banner says so. Your emails wait and go out as soon as it's checked, usually
within a few hours.

![Emails to clients: choose your visit emails, then press Edit beside an email to read or change it](emails-to-clients)

## See and change the emails

Open **Settings**, then **Messages**, **Emails to clients**. Every email is listed: quotes, jobs
and invoices, and visits. **View** shows one as your client sees it. On plans that include it,
**Edit** changes its wording.

## Visit emails

Under **Visit emails to clients**, choose which visit emails go out:

- when you book visits (several booked together are one email),
- when you move a visit to another day or time,
- when you cancel a visit or its job,
- **Reminder the day before**, for visits still booked,
- and **On my way**, off until you turn it on: whoever's going taps **On my way**, and the client
  gets their arrival time.

Press **Save visit emails**. You can still skip the email for one change from the visit form.

## Your own templates

Templates you add under **Your own templates** show up in the send form for quotes and invoices:
a follow-up, a seasonal offer, a thank-you. If the quote or invoice has a **Message to client**,
it goes after the greeting of whichever wording you start from ("Hi Maria,"), or above it when
the wording doesn't start with one.

Placeholders like {{client_name}} are filled in for each client. Write each one with two curly
brackets on each side, or it can't be saved. {{client_first_name}} is a person's first name, so
"Maria Lopez" gets "Hi Maria,". A company gets its whole name: "Hi Green Valley Dental LLC,". A
client counts as a company when its name is the same as its company name, or ends like a
company's, such as LLC, Inc or Co. With no name at all, "Hi {{client_first_name}}," reads
"Hello,". This works in templates you've already changed too. If a placeholder is empty, like a quote with no
title, the subject leaves it out, with a colon or dash just before it and any brackets around
it. Check the preview for anything else.

## Let automations follow up

**Automations**, under **Settings**, then **Workflow**, sends things for you when something
happens, like thanking a client when a job is done, or makes the invoice when a job is finished.

![Automations: press Turn on beside a ready-made one, then change its wording if you like](automations)

1. Under **Ready-made automations**, press **Turn on** beside one.
2. Change its wording or timing if you like.

**Invoice when the job is done** emails the invoice as soon as you complete a job. To look it
over first, edit the automation and under **Create an invoice for the completed job** choose
**Keep it as a draft for me to check**. The draft waits under **Invoices** for you to send.

Once you've added one, **On** or **Off** shows beside it. Press it to open that automation.

To build your own, press **New automation** and choose when it should run. **A visit is booked**
counts from the booking: for a reminder the day before a visit, use **Reminder the day before**
under **Visit emails** instead.

**Recent activity** shows what your automations did, and what they skipped and why. Automations
come with some plans.
