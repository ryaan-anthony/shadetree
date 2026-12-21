---
id: QTE-11
title: "Quote page: quicker approval, and one card for the work"
domain: quotes
milestone: M6
depends_on: [QTE-05, JOB-09, QTE-09, PLT-29]
---
# QTE-11 · Quote page: quicker approval, and one card for the work

> Requirements: [05-quotes](../../plans/05-quotes.md) R24

## Summary

The owner UI/UX audit of 2026-12-19 found two slow spots on the quote page. First, recording
an approval given by phone or in person. On a sent quote, "Mark approved" is a small button
in a card, and its note must be typed each time. Second, an approved quote lists the same
lines three times: in Jobs, in Progress and in the document. Make recording an approval quick,
and show each line's work in one place. Triage:
[owner audit triage](../../audits/owner-ux-audit-triage.md) (Q-3a, Q-3d, Q-5c). Mockup:
[quote-approval](../../mockups/app/quote-approval.html).

## User stories

- As an owner who just got a yes on the phone, I want to record it quickly.
- As an owner, I want to see each line's job and progress in one place.

## Acceptance criteria

- [x] "Mark approved" stays a Secondary in the Client response card; a sent quote has no
      Primary (PLT-14).
- [x] Mark approved offers one-tap choices. A choice fills in the note, which can still be
      edited. The note stays required (QTE-05). With no choices, it asks for a note as today.
- [x] The business edits its choices (add, rename, reorder, remove) in Settings → Workflow, in
      a "Recording an approval" card under How you work, and the dialog links there for people
      who can change settings. A new business starts with "By phone", "In person" and "By email".
- [x] An approved quote shows each line's job and progress in the Progress card, with the
      quote's jobs and their status. The Jobs card goes. The client document below keeps its
      line list, and nothing else is repeated (PLT-20).
- [x] The one card keeps everything Jobs and Progress show today: each line's job links, done,
      to do, "Not going ahead", billed and still expected.
- [x] Quotes split across jobs, change orders and quotes with nothing done yet read correctly.
- [x] At 360 px the card stacks and nothing is cut off.
- [x] Technicians see what they see today (QTE-07); the cross-tenant check still holds.

## Out of scope

- The quote page's Primary for approved quotes (PLT-14 Decisions).
- Duplicate "Send again" (PLT-29).

## Decisions

- "Mark approved" isn't a sent quote's Primary: it keeps PLT-14's "none" (owner, 2026-12-19).
- Mark approved offers one-tap choices, and the business can edit them (owner, 2026-12-19).
- The merged line-by-line view lives in the Progress card; the job links move into it
  (owner, 2026-12-19).
- The choices are edited in Settings → Workflow, in a "Recording an approval" card under How
  you work (owner, 2026-12-19).
- A new business starts with the choices "By phone", "In person" and "By email"
  (owner, 2026-12-19).
