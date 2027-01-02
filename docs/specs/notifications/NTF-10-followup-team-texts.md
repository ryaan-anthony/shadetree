---
id: NTF-10
title: Follow-up, confirmation and team texts
domain: notifications
milestone: M6
depends_on: [NTF-09, NTF-04, NTF-02]
---
# NTF-10 · Follow-up, confirmation and team texts

> Requirements: [08-notifications](../../plans/08-notifications.md) R22

> **On hold (2027-01-01):** written for texts Shadetree sends itself, which are on hold (#810).

## Summary

The second round, once clients' texts have run well for a while: automations can text, clients can
confirm a visit by replying, and owners and technicians can get the few things that can't wait.

## User stories

- As an owner, I want a quote nobody answered to get a friendly text after three days.
- As an owner on a roof, I want a text when a new request comes in.
- As a dispatcher, I want to know who confirmed tomorrow's visits without calling everyone.

## Acceptance criteria

- [ ] Automations can send a text, an email or both, with NTF-04's safeguards. The quote follow-up and
      overdue invoice recipes offer it. They stop once the quote is answered or the invoice is paid.
- [ ] The reminder can ask for "Reply C to confirm". A C (or yes) marks the visit confirmed, for the visit
      that reminder was about. Anything else is an ordinary message for the office.
- [ ] The schedule shows confirmed and not yet answered visits.
- [ ] Each member can add and verify a mobile number (a code by text) and choose texts per kind.
- [ ] Owners and office: new request, quote approved, a client replied, a payment problem.
      Technicians: a visit today or tomorrow is assigned, moved or cancelled.
- [ ] Team texts start off, keep each person's own quiet hours, and count toward the allowance.
- [ ] A STOP from a team member's number stops those texts too, and their settings say so.
- [ ] Sign-in codes are never sent by text.
- [ ] Tests cover matching a C to its visit, repeats, roles, verification and tenancy.

## Out of scope

- Promotions, review requests and mass texts. Running the app by text (moving a visit, marking it done).

## Decisions

- After NTF-09, not with it (owner, 2026-12-30).

## Open questions

- None.
