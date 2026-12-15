---
id: PLT-23
title: "Design system: admin restyle"
domain: platform
milestone: M6
depends_on: [PLT-14, PLT-15, PLT-16, PLT-17, PLT-19, PLT-21]
---
# PLT-23 · Design system: admin restyle

> Requirements: [01-platform](../../plans/01-platform.md) R29

## Summary

The staff admin moves to a light, commerce-admin look on Shadetree's tokens: a light sidebar
beside an inset content frame, ringed white cards, figure strips and dense rows. It is a restyle,
not a rebrand: no new data, behaviour or copy. The approved mockups are on the owner's (private)
[design canvas](https://claude.ai/artifact/GusRfkKNi3e8iHDzjEx5af), one page per screen group
(#432–#437); it is the source for every measurement, and each PR's before-and-after screenshots
stand in for it. The operator console, marketing site and client pages don't change.

## User stories

- As an owner, I want the admin to feel calm and professional, so that I trust it with my business.
- As a crew member on a phone, I want the same pages to stay easy to tap and read.

## Acceptance criteria

- [ ] **Shell:** a light sidebar (the shade surface) runs the full height beside the top bar; its
      rows are 32px at 13px with count chips, and a white pill marks the current page. The business
      switcher and "Collapse menu" sit at its top, the quota card and account foot at its bottom.
      Content sits in a raised frame with the dialog radius (14px), padded 32/40px from the
      mockups' 1440px width (24px sides below it, so wide tables fit). The Team page's Members
      table fits beside "Invite someone" at 1280px with the menu open: a role's Save goes under its
      picker when the column is short, and a long name or email wraps. Below 1280px "Invite
      someone" moves under the lists, so the table has the full width.
- [ ] **Collapse menu** hides the sidebar on desktop; phones keep the drawer, with 44px rows.
- [ ] **Top bar** keeps today's look and controls (Help, Notifications), with no logo.
- [ ] **Cards:** white, 10px corners, a 1px ring and a faint shadow in place of borders, a 15px
      title row over a hairline, 24px apart. Dense rows (10px by 18px) tint on hover: the record
      in ink at 500 over its client in muted 13px, overdue in danger at 600, "See all" as a link.
- [ ] **Figure strips:** related numbers in one card split by hairlines: a muted 13px label, the
      figure (PLT-15's 18px, tabular numerals) and an optional muted line.
- [ ] Buttons (PLT-14), tabs, segmented controls and menus (PLT-19), inputs, badges (PLT-17),
      banners, toasts and dialogs (PLT-21) take the canvas's look; ranks, tones and rules don't
      change. Icons use a 1.75 stroke.
- [ ] Every staff page with a mockup matches it at desktop and phone width, in the order Home,
      lists, detail pages, settings and forms, schedule and My day, builders and dialogs. Pages
      without one use the restyled shell and kit, with no page-specific design.
- [ ] Colours, radii and shadows come only from theme tokens (PLT-17's check passes). Sidebar
      text, chips and the pill meet AA on the shade surface. In forced-colours mode, cards, the
      frame and the current-page pill keep a visible edge.
- [ ] "Collapse menu" says whether the menu is shown (aria-expanded), and focus lands on the
      control that brings it back.
- [ ] The design-system sweep gains checks for the shell and card patterns; the axe sweep, the
      feedback and empty-state checks and the 390px overflow test pass.
- [ ] The operator console, marketing site and client pages keep their markup and stylesheet
      classes, checked by a test.
- [ ] The guided tour's targets, the drawer and the style guide keep working; the style guide shows
      the card, row and figure-strip patterns.
- [ ] Help screenshots are retaken; before-and-after screenshots at 1280 and 390 go to the owner.

## Out of scope

- New data, behaviour or copy; the type scale (PLT-15 stays); a warning-tone toast.
- The operator console, marketing site, legal pages, client pages, PDFs and emails, and the
  account and legal-acceptance pages (they use the public layout).

## Implementation notes

- #487 (QA): the top bar is the solid canvas (no see-through blur), so the page doesn't show
  through it on scroll; Sign out is a labelled item in the account menu opened from your name (owner, 2026-12-14); the business name shows in
  full on hover and the email wraps; notes (`whitespace-pre-line`) wrap long unbroken text.
- Collapse menu is remembered per browser. While it's collapsed, the top bar shows the menu button
  phones already have, on desktop too, to bring the menu back: the only change to the top bar's
  layout (#487 later made its background solid).
- Pages (#438): quote, job and invoice summaries are figure strips (two by two on phones); job
  and invoice totals sit in a right column; detail pages keep 24px gaps; visits show a calendar
  leaf and titles beside names. Week blocks keep one line each (narrow ones wrap time and name); staff
  checkboxes are the kit's. #468: after Previous or Next, focus returns to that button (or the
  other, at either end). #462: a member's email wraps as a unit, breaking only before the @.
  Not as drawn: no breadcrumb (unapproved copy); Plan keeps QA's later strip.

## Decisions

- Top bar layout unchanged, no logo; PLT-15's 18px figure (owner, 2026-11-23). Background made
  solid for #487.
- Approved: the light sidebar, figure strips, inset frame and collapsible menu (owner, 2026-11-30).
- No warning-tone toast (owner, 2026-11-30).
- Mockup data follows the dev seeds: Dana Whitaker owns Oakline, on Pro (#615; it was Starter, 3 of 30 quotes, then), and
  *Backyard trees and gutters* is Grace Chen's (owner, 2026-11-30).
- Team page: "Invite someone" sits beside the lists from 1280px and under them below it
  (owner, 2026-12-01).
