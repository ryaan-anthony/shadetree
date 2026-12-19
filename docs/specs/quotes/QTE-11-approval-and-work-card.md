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
[owner audit triage](../../audits/owner-ux-audit-triage.md) (Q-3a, Q-3d, Q-5c).

## User stories

- As an owner who just got a yes on the phone, I want to record it quickly.
- As an owner, I want to see each line's job and progress in one place.

## Acceptance criteria

- [ ] Mark approved offers the one-tap choices the Open questions settle, if any. A choice
      fills in the note, which can still be edited. The note stays required (QTE-05).
- [ ] An approved quote shows each line's job and progress in one card. The client document
      below keeps its line list, and nothing else is repeated (PLT-20).
- [ ] The one card keeps everything Jobs and Progress show today: each line's job links, done,
      to do, "Not going ahead", billed and still expected.
- [ ] Quotes split across jobs, change orders and quotes with nothing done yet read correctly.
- [ ] At 360 px the card stacks and nothing is cut off.
- [ ] Technicians see what they see today (QTE-07); the cross-tenant check still holds.

## Out of scope

- The quote page's Primary for approved quotes (PLT-14 Decisions).
- Duplicate "Send again" (PLT-29).

## Open questions

- Should "Mark approved" be a sent quote's Primary? PLT-14 decided a sent quote has none
  (owner, 2026-11-22). Most clients approve through their link.
- Should Mark approved offer one-tap choices at all (the report suggests by phone, in person,
  by email)? If so, which, and are they the business's to edit?
- Which card keeps the merged view: Jobs or Progress?
