---
id: PLT-28
title: "Builders: totals while you type, and Send within reach"
domain: platform
milestone: M6
depends_on: [QTE-01, PAY-01, QTE-10, PLT-27]
---
# PLT-28 · Builders: totals while you type, and Send within reach

> Requirements: [01-platform](../../plans/01-platform.md) R34

## Summary

The owner UI/UX audit of 2026-12-19 found that a builder's totals stay at $0.00 until the
autosave comes back: about a second locally, up to two on staging. On a phone the quote and
invoice builders are 4.5 screens tall, with Send at the top, Totals at the bottom, and a
footer that says "Send it from the top of the page". The QTE-01 mockup already shows the
answer: totals as you type, and Send beside the total. This applies to the quote, invoice and
change-order builders. Triage: [owner audit triage](../../audits/owner-ux-audit-triage.md)
(Q-1, Q-2b, Q-2c, I-2b).

## User stories

- As an owner pricing a job, I want the total to change as I type, so I can quote with
  confidence.
- As an owner on a phone, I want to send from where I see the total.

## Acceptance criteria

- [ ] Line amounts, subtotal, discounts, tax and total change as you type, before the save
      returns, in all three builders.
- [ ] The saved figures always win: if they differ from what was shown, the page shows the
      saved ones. A refused save still leaves the totals as last saved (QTE-01, #493).
- [ ] Totals shown while typing match the saved ones for percent and amount discounts, mixed
      tax rates, a tax-exempt client and change-order lines (tests on the same cases).
- [ ] The Totals card has the builder's Send (or Send for review) under the total.
- [ ] On a phone, a bar at the bottom shows the total and Send while you scroll, at 360 px.
- [ ] The footer no longer sends you to the top of the page.
- [ ] A technician's builder shows the same, with its own action (QTE-07).
- [ ] Empty builder: the bar shows $0.00 and Send is unavailable, as today.

## Out of scope

- Moving the builders' page header (PLT-14 left their toolbars alone).
- The "$" on money boxes (PLT-25) and the Totals card under the top bar (PLT-26).

## Open questions

- **(blocking)** Is the short wait acceptable as "live" (QTE-01), or should totals be worked
  out as you type, as above?
- Keep Send in the page header too, or only in the Totals card and the phone bar?
