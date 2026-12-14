---
id: BIL-06
title: Quota meter
domain: billing
milestone: M6
depends_on: [BIL-03, BIL-05]
---
# BIL-06 · Quota meter

> Requirements: [09-billing](../../plans/09-billing.md) R14

## Summary

Usage shows today beside Send, on Home and in Settings → Plan, and a notice appears from 80%
(BIL-02, BIL-03). An owner should be able to see where they stand from any page without going
looking. Add a small meter at the foot of the sidebar, like a usage view: a bar with clients
served (#615) of the limit and the reset date. The existing notices stay.

## User stories

- As an owner, I want to glance at the sidebar and know I've served 3 of my 10 free clients, so
  the limit never surprises me.
- As an office manager, I want to know when we're close, so I can tell the owner before a quote
  is held up.

## Acceptance criteria

- [x] Every staff page (desktop sidebar and the phone drawer) shows the meter for the current
      business to people with office access or business settings (Owners, Admins, custom roles
      with either), always, however little is used: a label, a bar, "3 of 10" and "Resets Dec 1"
      (the reset date in the business's time zone, BIL-02). Others don't see it.
- [x] The label says what it counts, as #289's wording does: "Free clients served this month", or
      "Pro clients served this billing period (trial)" (#590, #615).
- [x] The bar's state follows BIL-03: normal; approaching (from the warning threshold); then
      "Limit reached" once used reaches the limit (no grace send). Each state is said in words as
      well as colour, using the theme's tones. Over the limit, which only happens after a
      downgrade mid-period, it reads "11 of 10 · Limit reached" with the bar full.
- [x] Unlimited plans show the count without a bar ("42 clients served this billing period · no
      limit"). A plan that doesn't include serving clients says so (linked as below).
- [x] During a trial it shows the trial plan's limit, marked "(trial)", and "Trial ends Dec 3"
      when the trial ends before the reset (BIL-05). A lapsed or past-due business shows the plan
      it's on now.
- [x] After a plan change mid-period, the next page shows the new plan's label and limit, with
      the count and reset date of the usage period then in force (BIL-02), matching Settings →
      Plan.
- [x] The meter links to Settings → Plan only for people with business settings (which that page
      needs); for everyone else it's plain text.
- [x] It's readable by assistive technology as one meter with its value and limit ("3 of 10 free
      clients served, resets December 1"); over the limit the value is held at the limit and the
      text gives the real number ("11 of 10"). It meets contrast on the sidebar, has no animation,
      and fits at 360 px.
- [x] The count is the same number Settings → Plan and Home show, is current on each page load,
      and adds at most one fast query per page.
- [x] BIL-03's notices (builder, send page, Home) and Home's allowance line are unchanged.
- [x] Operators viewing as a member (OPS-03) see it read-only, by that member's rules.
- [x] Tests cover each state (over the limit after a downgrade too), unlimited and not-included plans, a trial, a
      mid-period plan change, who sees it, the link rule, and that another business's usage is
      never shown.

## Implementation notes

- A sidebar partial (also the phone drawer) using the business's entitlements, so the count is
  the one query Home, the notices and Settings → Plan already make. Not on a suspended business.
- Read as text in a "Client usage" region ("11 of 10 used · Limit reached, Resets Dec 1"), with the
  bar hidden: Chrome doesn't pass on a meter's value text, which would leave a bare, clamped
  number (review of #341). Approaching adds how many are left ("Nearly used, 2 left").

## Out of scope

- Team size in the meter; it stays on Settings → Plan. Storage joins the meter from 80% (BIL-07).
- Usage history charts (operators have history, BIL-02).
- Live updates without a page load.

## Decisions

- Shown to people with office access or business settings; technicians and quote-only members
  see usage beside Send (BIL-02) instead (owner, 2026-11-22).
- Numbers ("3 of 10"), not a percentage (owner, 2026-11-22).
- The reset date ("Resets Dec 1"), not a countdown (owner, 2026-11-22).
- Always shown, not only near the limit (owner, 2026-11-22).
- Unlimited plans show the count with no bar (owner, 2026-11-22).
- No grace send: "Limit reached" from used = limit; BIL-03's "1 extra left" is gone (owner
  decision 2026-11-22: no grace send; built in #328).
- Operators viewing as a member see it read-only, with the Plan link only if that member could
  open the Plan page (coordinator, follows existing behaviour).
- The approaching state reads "Nearly used" (coordinator).
- #590 (R3-61, 2026-12-02): checked against BIL-02/03 and the plan page: only a quote's first
  send counts, in code too. The meter's label now says so: "Free quotes sent this month".
- #615 (owner, 2026-12-09): the meter counts clients served instead ("Free clients served this
  month"): a client counts once when they get a quote, a visit or an invoice.
- #701 (owner, 2026-12-14, `docs/mockups/app/sidebar-plan-card.html`), replacing "always shown",
  "unlimited plans show the count" and who sees it: Owners and Admins only; on a limited plan the
  meter with Upgrade (amber "N left" and what Pro changes, red with what waits); a trial shows its
  days left and Keep, adding what Free allows in its last 3 days; an unlimited plan shows nothing
  unless a payment failed or a cancellation ends within 7 days. Storage from 80% is unchanged.
