---
id: NTF-06
title: Text message gateway
domain: notifications
milestone: M6
depends_on: [NTF-01, PLT-10]
---
# NTF-06 · Text message gateway

> Requirements: [08-notifications](../../plans/08-notifications.md) R16, R17

## Summary

Shadetree can send and receive text messages through a gateway we run, safely enough to put
businesses on it: opt-outs always hold, replies aren't lost, junk never reaches a business, and
staging can't text a real client. Nothing client-facing uses it yet (NTF-09).

## User stories

- As a client, I want STOP to work the first time, so that I trust the texts I do get.
- As the operator, I want to see that texts are flowing, and be told when they aren't.
- As a developer, I want to swap the gateway for a provider without touching the features on top.

## Acceptance criteria

- [x] Texts go out in the background, with short retries for a gateway that's down and none for a
      number it refuses. Each is recorded per business: recipient, kind, related record, status.
- [x] A text is shown as queued, sent or not sent, never "delivered": the gateway doesn't report it.
- [x] If it can't be told whether a text went out, it isn't sent twice.
- [x] Pacing across all businesses: at most 10 a minute and 800 a day to start, both settings.
      Replies and "On my way" go first; what doesn't fit waits, then falls back to email (NTF-09).
- [x] Incoming texts arrive by webhook with a secret, only from the gateway. The gateway's inbox is
      also checked every few minutes, so a text missed while the app is down still arrives, once.
- [x] STOP, STOPALL, QUIT, END, REVOKE, OPT OUT, CANCEL and UNSUBSCRIBE, in any case or with stray
      punctuation, stop all texts to that number from every business at once: also those queued.
      One confirmation goes back. START undoes it. HELP answers with who we are and how to stop.
- [x] A business can't text a stopped number or turn it back on; only the client can.
- [x] Short codes, senders that aren't phone numbers, and numbers no business has texted go to a
      quarantine in the operator console: no reply, no notice to any business, deleted after 30 days.
      The operator can hand one to a business if it turns out to be real.
- [x] Nobody gets the same automatic answer more than once an hour, so two robots can't loop.
- [x] Staging texts only an approved list. It can have its own gateway and number or, one at a time,
      share production's. Development and test send nothing.
- [x] An operator turns text messages on or off in the console, without a deploy. Off means nothing is
      sent or read, and businesses can only read past conversations. Off in production to start, on in staging.
- [x] The console shows the last text in and out, the queue, today's count, and failures. An alert
      goes out when the gateway can't be reached or refuses several in a row.
- [x] Sending can be switched off for one business, or for all, without a deploy.
- [x] Phone numbers and message text stay out of logs and error reports.
- [x] Tests cover each opt-out word, duplicates, both arrival routes, quarantine, limits and tenancy.

## Out of scope

- Photos, group texts, short codes, numbers outside the US and Canada.
- A number per business: with a registered provider ([ADR 0036](../../adr/0036-text-messages-through-our-own-gateway.md)).

## Decisions

- Our own gateway first, a registered provider when use picks up; one shared number until then, and
  STOP covers every business because the client sees one number (owner, 2026-12-30).
- The router's text-message commands are all off (owner, 2026-12-30). The app signs in to it with its
  own limited user.

## Open questions

- What the router's webhook really posts, how it splits long texts, and how many its inbox holds:
  check on the device ([runbook](../../runbooks/text-messages.md)). A long text that arrives in parts would
  be stored as several.

## Implementation

- `TextMessage` (a business's text), `TextSender` and `SendTextsJob` (one at a time, paced), `IncomingText`,
  `TextOptOut`, `TextKeyword`, `TextAnswers`; `TextGateway` and its `Rutos` adapter; `Inbound::TextsController`,
  `CheckTextInboxJob`; `Ops::TextsController`. Settings and set-up: [runbook](../../runbooks/text-messages.md).
- The app checks the router's certificate fingerprint before signing in, so a wrong URL never gets the password.
- Our answers to STOP, START and HELP are recorded on the business that texted that number last.
