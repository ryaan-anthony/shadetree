---
id: NTF-08
title: Text conversations with clients
domain: notifications
milestone: M6
depends_on: [NTF-06, NTF-07, NTF-02, CLI-05, JOB-04]
---
# NTF-08 · Text conversations with clients

> Requirements: [08-notifications](../../plans/08-notifications.md) R20

## Summary

A client can answer a text and reach the business. Each client has one conversation, on their page and
in a Messages list, where the office reads and replies. Texts say which quote, visit or invoice they're about.

## User stories

- As an office admin, I want replies in one place, so that nobody's question sits on a phone.
- As a technician, I want to see what the client on my visit just wrote.
- As a client, I want to text back "running late" and have someone see it.

## Acceptance criteria

- [x] One conversation per client, not per job. Texts we sent link to their quote, visit or invoice, and
      a reply shows the text it most likely answers.
- [x] A reply goes to the business that last texted that number, if it has done so in the last 90 days.
- [x] If two businesses texted it in the last 3 days, the reply waits in the operator console, with an
      alert, and the operator picks the business. Neither is told about the other. STOP doesn't wait.
- [x] A business can send a message back as "not for us", and it waits in the console the same way.
- [x] A text for a client the business has since deleted waits in the console, with an alert.
- [x] If two of a business's clients share the number, the reply goes to the one last texted, and staff can move it.
- [x] Messages lists conversations, unread first, with search. The client page shows the same one.
      Texts also appear on the client's timeline.
- [x] A new reply notifies the office (NTF-02), and the technician on that client's visit today.
- [x] When the client has no open request, quote, job or unpaid invoice, the business chooses what happens:
      notify the office (the default), also start a request, or also send its own automatic reply.
- [x] Staff see before sending when a client hasn't agreed, has stopped, or can't be texted, and why.
- [x] The box counts characters and says when a text will be sent as several.
- [x] The office sees every conversation; technicians only those of clients on their own visits, from the
      day before to the day after. Links in incoming texts aren't clickable.
- [x] A conversation can be marked done, and comes back on the next reply. A number can be blocked.
- [x] Erasing a client erases their texts; the data export includes them (INS-02).
- [x] Works at 360 px, with a keyboard and a screen reader. Empty states say how conversations start.
- [x] Tests cover routing (one business, two, shared numbers, none), roles and tenancy.

## Out of scope

- Mass texts and promotions (08-notifications D3). Photos. Reading a reply to approve a quote or pay.

## Decisions

- One conversation per client; replies follow the last business to text, and unclear ones wait for the
  operator; the office answers, technicians
  see their own visits' clients; the default for no open work is to notify the office, with no automatic
  reply (owner, 2026-12-30).

- The Messages mockup (#803) is approved (owner, 2026-12-30).
- Technicians read and don't write. Moving and "Not for us" act on the client's latest texts since our last
  one. One notice while a conversation stays unread, and another after an hour. The automatic reply goes at
  any hour, once a day at most. A blocked number isn't texted either, and its texts are
  quarantined. Technicians don't see texts about quotes and invoices: they have amounts and the client's links.
- The help article and demo data come with MKT-05, when texts go on sale.

## Open questions

- None.
