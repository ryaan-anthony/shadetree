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

- [x] Every plan has it, from the first day: no settings, no account elsewhere, no number to choose.
- [x] A quote or invoice can be sent by text. Text comes first when the client has a phone and no email;
      otherwise email does, one tap apart. Opening it counts as sent, as getting the link does.
- [x] After a visit is booked, moved or cancelled, the page offers the text if the client has no email.
- [x] On my way, and a changed arrival time, keep their text from the technician's phone.
- [x] Each opens the phone's messages app with the client's number and the words filled in. The words name
      the person and the business, say one thing, and link to the client's page where there is one.
- [x] On a computer, a code to scan opens it on the phone, and the message can be copied.
- [x] Texts to send lists tomorrow's visits and late invoices for clients with no email. Each can be
      opened, opened again or skipped. An invoice comes back no more than once a week.
- [x] Home shows how many are waiting, and a morning email does too, only when there are some. The email
      can be switched off with the other notifications.
- [x] The history of what was sent says "Opened as a text", with who and when: Send is tapped on the phone.
- [x] A client can be marked "Don't text": their texts aren't offered or listed.
- [x] Technicians see texts for their own visits only, and never amounts.
- [x] Tests cover each kind, phones and computers, roles and tenancy. Help articles are updated.

## Out of scope

- Texts that send themselves (#810), and replies inside Shadetree: they stay on the phone that sent the text.
- The mobile app, which can add phone notifications to the same list.

## Decisions

- Texts go from the business's own phone. Nothing about a texting provider reaches a business (owner, 2027-01-01).
- Small cash businesses come first: low effort to set up, easy to use (owner, 2027-01-01).
- Every plan has it, the free one too (owner, 2027-01-01).

## Open questions

- The morning email goes to the office; technicians see theirs on My day. Built that way, for the owner to confirm.
- A repeating series: its clients with an email get the whole schedule when it starts. Should a text be
  offered too? For now they get each visit's reminder.
- Spanish texts wait for the client language setting (PLT-24, #604).
