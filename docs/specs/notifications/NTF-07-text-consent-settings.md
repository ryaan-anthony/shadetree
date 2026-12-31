---
id: NTF-07
title: Text consent, settings and allowance
domain: notifications
milestone: M6
depends_on: [NTF-06, BIL-01, BIL-02, CLI-01, CLI-03]
---
# NTF-07 · Text consent, settings and allowance

> Requirements: [08-notifications](../../plans/08-notifications.md) R18, R19

## Summary

A Business plan business decides which texts its clients get and when, texts only people who agreed,
and can see how many texts it has left this month.

## User stories

- As an owner, I want to choose which texts go out, so that clients aren't bothered.
- As a 24/7 plumber, I want visit texts to go out at 2 am, because that's when I'm on my way.
- As a client, I want to be asked before I'm texted.

## Acceptance criteria

- [x] Texts are a Business plan feature, for paying businesses: not trials. Other plans see what it is
      and how to get it. After a downgrade nothing sends; history stays readable.
- [x] A client's phone is texted only with recorded consent: who said yes, when, how, and the wording.
      It comes from an unticked, optional box on the request form (a client we already
      had: staff turn it on from the request, since anyone can type a number), from staff recording that the client
      agreed (and how), or from the client texting the business first (enough to answer them).
- [x] A client who agreed still isn't texted until the business has scheduled a visit or a request's
      follow-up with them. Until then it's email only, quotes and invoices included.
- [x] Changing or removing a number, or moving it to another client, drops its consent; a couple who share
      one are each asked. Imports never add consent.
- [x] Each client shows Texts on, Not asked, or Stopped, and which number is texted when there are several.
- [x] Settings → Text messages: each kind of text (NTF-09) on or off, and quiet hours.
- [x] Quiet hours belong to the business: 8 am to 9 pm unless changed, or "Any time" for businesses that
      work around the clock. They use the time zone of the location doing the work.
- [x] What a person sends right then (On my way, a reply, a quote or invoice) isn't held. Automatic
      texts wait for the hours to start, except one about a visit that begins before they do.
- [x] Follow-ups and payment reminders (NTF-10) keep to 8 am to 9 pm, even with "Any time".
- [x] Each business has a monthly allowance, 1,000 texts to start, changeable per plan and per business.
      Settings → Plan shows what's used and when it resets. Owners hear at 80% and when it's used up.
- [x] At the limit, notices go by email only and nothing is charged. Replies to a client who wrote in
      the last day still go; so do STOP, START and HELP answers, which never count.
- [x] Owners and Admins change these settings. Tests cover roles, plans, consent, hours across time
      zones and daylight saving, the allowance and tenancy.

## Out of scope

- Buying more texts, or billing for them. Client-by-client choices beyond texts on or off.

## Decisions

- Business plan only (owner, 2026-12-30). Consent from the form's box, or recorded by staff; texts and
  email both for quotes and invoices, and the client's choice for visits (owner, 2026-12-30).
- Quiet hours are per business, for round-the-clock trades (owner, 2026-12-30).
- An allowance, "relatively high" (owner, 2026-12-30). 1,000 is about six texts for each of 160 visits.

- No texts until the business schedules something with the client (owner, 2026-12-30), so a number someone
  typed into the form isn't texted before a person has looked. A site visit or a call counts, and still
  does once it's done or cancelled. Someone who texted first can be answered.
- The words on the request form are approved with the legal pages before launch (MKT-05).

## Open questions

- None.

## Implementation

- `TextPolicy` (may it go, and when), `TextConsent`, `ClientTexting`, `TextKind`, `TextHours`, `TextAllowance`;
  Settings → Text messages (`Admin::TextSettingsController`), the client page's Contact card, and the request
  form's box. `TextMessage` asks when it's queued and `TextSender` again before it goes.
- Settings stay hidden until a listed plan has the `sms` feature (MKT-05). The console can switch it on for
  one business before then, trial or not.
- A long text counts as the several it's sent as. A plan with texts and no `texts` limit has 1,000 a month.
