---
id: PLT-25
title: "Owner audit: copy and format fixes"
domain: platform
milestone: M6
depends_on: [PLT-18]
---
# PLT-25 · Owner audit: copy and format fixes

> Requirements: [01-platform](../../plans/01-platform.md) R31

## Summary

The owner UI/UX audit of 2026-12-19 found words and formats that slow an owner down or say
something untrue. Money boxes in the builders have no "$". Confirmations are all titled "Are you
sure?". A check payment reads "Check Check #1042". Save buttons don't say what they save. The
Complete dialog calls completing final, but a Reopen button follows it. These are copy and
format changes only, with no change to what any action does. Triage:
[owner audit triage](../../audits/owner-ux-audit-triage.md) (Q-4a, I-2c, S-4a, I-1b, I-3b,
I-3c, S-3a, S-3b, I-2a, P-1b, P-3b).

## User stories

- As an owner, I want every box and button to say what it holds or does, so I don't stop to
  work it out.

## Acceptance criteria

- [x] Every money amount typed in the quote, invoice and change-order builders shows the
      business's currency symbol, as Record a payment does. A discount shows the symbol when
      it's an amount and "%" when it's a percentage.
- [x] Estimated hours on the visit form shows its unit beside the number.
- [x] Each confirmation dialog has a title naming its action (for example "Create the
      invoice?"), not "Are you sure?".
- [x] A recorded payment's method and reference read once on the invoice page, the job page and
      the receipt email: "Check #1042" stays "Check #1042". The reference's
      hint shows an example without the method.
- [x] Every save button names what it saves: the Business, Documents and Request form tabs,
      and the built-in email templates (today "Save changes" and "Save").
- [x] Every "tick", "ticked" and "untick" in the app and its help reads "check", "checked" and
      "uncheck".
- [x] The Complete dialog's words agree with Reopen.
- [x] The invoice builder doesn't say a quote discount is "not applied yet" when the draft
      already applies all of it, and its field stays usable, with what's left unapplied shown
      under it.
- [x] Everything above reads the same at 360 px.

## Out of scope

- Which button is primary, and where actions sit (PLT-27, PLT-29).
- Payment method defaults: PAY-05 decided there's none.

## Decisions

- Complete dialog: keep "Completing is final" and add "You can reopen it until it's invoiced."
  (owner, 2026-12-19).
- "Tick / ticked / untick" become "check / checked / uncheck" app-wide, as US wording (owner,
  2026-12-19).
- Quote discount field, when the draft applies all of it: don't hide the control completely,
  which would leave the user stuck with no way to switch back to "Apply later". Keep the "Apply
  now" / "Apply later" choice visible (or toggleable) while editing the draft, and show
  "Remaining unapplied quote discount: $X" under it as read-only context, the actual amount
  ($0.00 once the draft applies all of it) (owner, 2026-12-19).
  This replaces the owner's earlier answer, also 2026-12-19, to hide the field.
- The amount box with "Apply all" (typing 0 means apply later), and the read-only "Remaining
  unapplied quote discount" line under it, is fine as that choice; no explicit "Apply later"
  control (owner, 2026-12-19).
- At 1280 each line's discount stays on one row (owner, 2026-12-19).
- The save buttons are named "Save business details", "Save documents", "Save request form" and
  "Save email template" (owner, 2026-12-19).
- The schedule's drag warning is titled "Move this visit anyway?" (owner, 2026-12-19).
