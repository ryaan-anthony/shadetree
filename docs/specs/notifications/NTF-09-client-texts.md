---
id: NTF-09
title: Texts to clients, from your own phone
domain: notifications
milestone: M6
depends_on: [NTF-02, CLI-01, QTE-04, JOB-05, JOB-12, PAY-02]
---
# NTF-09 · Texts to clients, from your own phone

> Requirements: [08-notifications](../../plans/08-notifications.md) R21

## Summary

Many small businesses have only a phone number for a client. Shadetree writes the text, and someone at the
business taps Send in their own messages app. There's nothing to set up.

## User stories

- As an owner who only collects phone numbers, I want to send a quote by text in two taps.
- As an owner, I want to be reminded who to text about tomorrow, so that nobody is out when we arrive.

## Acceptance criteria

- [ ] It works from the first day: no settings, no account elsewhere, no number to choose.
- [ ] A quote or invoice can be sent by text. Text comes first when the client has a phone and no email;
      otherwise email does, one tap apart. It counts as sent once Messages is opened, and can be undone.
- [ ] After a visit is booked, moved or cancelled, the page offers the text if the client has no email.
- [ ] On my way, and a changed arrival time, keep their text from the technician's phone.
- [ ] Each opens the phone's messages app with the client's number and the words filled in. The words name
      the person and the business, say one thing, and link to the client's page where there is one.
- [ ] On a computer, a code to scan opens it on the phone, and the message can be copied.
- [ ] Texts to send lists tomorrow's visits and late invoices for clients with no email. Each can be
      opened, opened again or skipped. An invoice comes back no more than once a week.
- [ ] Home shows how many are waiting, and a morning email does too, only when there are some. The email
      can be switched off with the other notifications.
- [ ] Shadetree says "Opened", never "Sent" or "Delivered", with who and when, in the history.
- [ ] A client can be marked "Don't text": their texts aren't offered or listed.
- [ ] Technicians see texts for their own visits only, and never amounts.
- [ ] Tests cover each kind, phones and computers, roles and tenancy. Help articles are updated.

## Out of scope

- Texts that send themselves (#810), and replies inside Shadetree: they stay on the phone that sent the text.
- The mobile app, which can add phone notifications to the same list.

## Decisions

- Texts go from the business's own phone. Nothing about a texting provider reaches a business (owner, 2027-01-01).
- Small cash businesses come first: low effort to set up, easy to use (owner, 2027-01-01).

## Open questions

- Which plans? Suggested: every plan, since it costs us nothing per text.
- Who gets the morning email? Suggested: owners and office. Technicians see their own on My visits.
- Spanish texts wait for the client language setting (PLT-24, #604).
