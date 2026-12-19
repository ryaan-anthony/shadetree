---
id: PLT-26
title: "Owner audit: controls that explain themselves and stay in view"
domain: platform
milestone: M6
depends_on: [PLT-14, PLT-19]
---
# PLT-26 · Owner audit: controls that explain themselves and stay in view

> Requirements: [01-platform](../../plans/01-platform.md) R32

## Summary

The owner UI/UX audit of 2026-12-19 found small visual faults:
- Icon-only buttons with no hint.
- A builder's Totals card that slides under the top bar when you scroll.
- A Send message box that cuts off its last line on a phone.
- No one rule for the pager on lists that fit on one page.
- A Sort select whose label pushes it out of line.
- A line's description that doesn't look like it opens.

All of them are visual fixes in the kit, with no workflow change. Triage:
[owner audit triage](../../audits/owner-ux-audit-triage.md) (D-3a, Q-4b, Q-4c, Q-2a, Q-6c,
C-5a, C-5b, I-4b).

## User stories

- As an owner, I want to know what a button does before I press it.
- As an owner, I want nothing on the page hidden behind something else.

## Acceptance criteria

- [x] Every icon-only button on staff pages shows its name on hover and on keyboard focus:
      Help and Notifications in the top bar, and a line's Move up, Move down and Remove in
      the builders. The kit makes this the default for icon-only buttons.
- [x] A card that stays in place while the page scrolls stops below the top bar. This covers
      the quote, invoice and change-order builders' Totals and Branding's preview, at 1280 px.
- [x] A line's Description looks like something that opens (a marker or "Add a description")
      and says when it's filled in.
- [x] Message boxes on the Send pages grow with their text, so the last line is never cut
      off, at 1280 and 360 px.
- [x] On the Clients list, the Sort select lines up with the search box, with or without a
      visible label.
- [x] Lists that fit on one page follow one rule for the pager (see Decisions), the same
      on Clients, Quotes, Jobs, Invoices, Requests and Support.
- [x] The design-system checks (PLT-14's page list) fail when an icon-only button has no hint.

## Out of scope

- Visible text labels in the top bar: PLT-23 decided it keeps today's look (owner, 2026-11-23).
- Sticky action bars (PLT-27) and the builders' Send bar (PLT-28).
- The operator console's pager: PLT-23 keeps that console unchanged, so it still shows
  Previous and Next on one page.

## Decisions

- Hide Previous and Next when a list fits on one page (keep "Showing 1–6 of 6"), as Requests
  and Support do (owner, 2026-12-19).

## Open questions

- What does a line's Description say once it's written? The empty state is "Add a description".
  Built for now: "Description · added". Other options: "Description" followed by its first
  words, muted; or "Edit description". A line with a description opens with it showing, so
  this mostly shows after someone closes it.
