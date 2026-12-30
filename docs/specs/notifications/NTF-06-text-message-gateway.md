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

- [ ] Texts go out in the background, with short retries for a gateway that's down and none for a
      number it refuses. Each is recorded per business: recipient, kind, related record, status.
- [ ] A text is shown as queued, sent or not sent, never "delivered": the gateway doesn't report it.
- [ ] If it can't be told whether a text went out, it isn't sent twice.
- [ ] Pacing across all businesses: at most 10 a minute and 800 a day to start, both settings.
      Replies and "On my way" go first; what doesn't fit waits, then falls back to email (NTF-09).
- [ ] Incoming texts arrive by webhook with a secret, only from the gateway. The gateway's inbox is
      also checked every few minutes, so a text missed while the app is down still arrives, once.
- [ ] STOP, STOPALL, QUIT, END, REVOKE, OPT OUT, CANCEL and UNSUBSCRIBE, in any case or with stray
      punctuation, stop all texts to that number from every business at once: also those queued.
      One confirmation goes back. START undoes it. HELP answers with who we are and how to stop.
- [ ] A business can't text a stopped number or turn it back on; only the client can.
- [ ] Short codes, senders that aren't phone numbers, and numbers no business has texted go to a
      quarantine in the operator console: no reply, no notice to any business, deleted after 30 days.
      The operator can hand one to a business if it turns out to be real.
- [ ] Nothing automatic answers the same number more than once an hour, so two robots can't loop.
- [ ] Staging has its own gateway and number, and texts only an approved list. Production refuses
      staging's gateway, and the other way round. Development and test send nothing.
- [ ] The console shows the last text in and out, the queue, today's count, and failures. An alert
      goes out when the gateway can't be reached or refuses several in a row.
- [ ] Sending can be switched off for one business, or for all, without a deploy.
- [ ] Phone numbers and message text stay out of logs and error reports.
- [ ] Tests cover each opt-out word, duplicates, both arrival routes, quarantine, limits and tenancy.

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
  check on the device first. The rest of this spec doesn't depend on the answer.
