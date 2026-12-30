---
id: NTF-09
title: Texts to clients about their work
domain: notifications
milestone: M6
depends_on: [NTF-07, NTF-08, NTF-03, QTE-04, JOB-05, JOB-12, PAY-02, PAY-04]
---
# NTF-09 · Texts to clients about their work

> Requirements: [08-notifications](../../plans/08-notifications.md) R21

## Summary

Clients who agreed get a short text when something about their work matters now: a visit is booked,
moved, tomorrow or on its way; a quote or invoice is ready; a payment arrived.

## User stories

- As a client, I want a text the day before and when they're on the way, so that I'm home.
- As an owner, I want quotes read within the hour, not found in an inbox next week.

## Acceptance criteria

- [ ] Texts for: visit booked, moved, cancelled; the reminder the day before; On my way and a changed
      arrival time; quote ready; change to approve; invoice ready; payment receipt.
- [ ] They start on for visits, quotes and invoices, and off for receipts. Each can be switched off.
- [ ] Every text names the business first, says one thing, links to the client's page where there's one,
      and ends with how to stop ("Reply STOP to end texts").
- [ ] Each starts as one text (160 characters) with an ordinary business name, in plain letters.
- [ ] The business can edit the words within limits, with a preview and a count. The name, link and
      stop line stay (NTF-03).
- [ ] Quotes and invoices go by email and text; the send page shows both and either can be unticked.
      A client with no email can be sent one by text alone.
- [ ] Visit texts follow the client's choice: text, email or both. Email until they choose.
- [ ] If a text can't go (no consent, stopped, limit, gateway down) the email still goes, and the record
      says why. With no email either, the office is told.
- [ ] The same news isn't texted twice, and several visit changes close together make one text, as with email.
- [ ] New-account limits and the wording checks that guard email guard texts too.
- [ ] The quote, invoice and visit show the text beside the email in their history.
- [ ] On my way uses this when it's on, and keeps the "text from my phone" link when it isn't.
- [ ] Tests cover each kind, the choices, the fallbacks and tenancy. Help articles are updated.

## Out of scope

- Follow-ups, "Reply C to confirm" and texts to the team (NTF-10). Review requests.

## Decisions

- Texts and email both for quotes and invoices; the client's choice for visits (owner, 2026-12-30).

## Open questions

- Spanish texts wait for the client language setting (PLT-24, #604).
