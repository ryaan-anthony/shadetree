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

Rebuilt by #701 (owner, 2026-12-14; `docs/mockups/app/sidebar-plan-card.html`).

- [x] Every staff page (desktop sidebar and the phone drawer) shows the card to people with
      business settings (Owners, Admins, custom roles with it). Others don't see it; office-only
      roles see usage on Home and beside Send (BIL-02, BIL-03).
- [x] A plan with a client limit (Free): the plan's name, a bar, "3 of 10 clients this month" and
      "Resets Dec 1" (the business's time zone, BIL-02). The bar follows BIL-03: normal;
      approaching, amber with "2 left" and what the recommended plan changes; "Limit reached" at
      the limit (no grace send), red, with what waits. Each state is said in words as well as
      colour. Over the limit after a downgrade it reads "11 of 10 … Limit reached", bar full.
- [x] A trial shows its days left, a bar of the trial's days and when it ends; in its last 3 days
      the bar is amber and it adds what Free allows.
- [x] A plan with no client limit shows no card unless something needs doing: a failed or unpaid
      renewal (BIL-05), or a cancellation ending within 7 days. A plan without serving clients
      says so. Photos and attachments show from 80% of the plan's space (BIL-07), on any plan.
- [x] After a plan change mid-period, the next page shows the new plan, with the count and reset
      date of the usage period then in force (BIL-02), matching Settings → Plan.
- [x] Its link: Upgrade (limited plan), Keep (trial, cancellation) or Update card (failed renewal)
      for people who can buy; "Plan" for others with business settings.
- [x] Readable by assistive technology as text in a labelled region; the bar is decoration. It
      meets contrast on the sidebar, has no animation, and fits at 360 px.
- [x] The count is the same number Settings → Plan and Home show, current on each page load: one
      count of clients served a page; a cancellation adds one subscription lookup, only on an
      unlimited, active plan.
- [x] BIL-03's notices (builder, send page, Home) and Home's allowance line are unchanged.
- [x] Operators viewing as a member (OPS-03) see it by that member's rules.
- [x] Tests cover each state, the trial, a failed and an unpaid renewal, a cancellation ending,
      storage alone, who sees it, the link rule, and that another business's usage is never shown.

## Implementation notes

- A sidebar partial (also the phone drawer) using the business's entitlements, so the count is
  the one query Home, the notices and Settings → Plan already make. Not on a suspended business.
- Read as text in a labelled region ("Client usage", "Trial", "Billing", "Storage"), with the bar
  hidden: Chrome doesn't pass on a meter's value text, which would leave a bare, clamped number
  (review of #341).

## Out of scope

- Team size in the meter; it stays on Settings → Plan. Storage joins the meter from 80% (BIL-07).
- Usage history charts (operators have history, BIL-02).
- Live updates without a page load.

## Decisions

- ~~Shown to people with office access or business settings; technicians and quote-only members see usage beside Send (BIL-02) instead (owner, 2026-11-22).~~ (replaced by #701)
- Numbers ("3 of 10"), not a percentage (owner, 2026-11-22).
- The reset date ("Resets Dec 1"), not a countdown (owner, 2026-11-22).
- ~~Always shown, not only near the limit (owner, 2026-11-22).~~ (replaced by #701)
- ~~Unlimited plans show the count with no bar (owner, 2026-11-22).~~ (replaced by #701)
- No grace send: "Limit reached" from used = limit; BIL-03's "1 extra left" is gone (owner
  decision 2026-11-22: no grace send; built in #328).
- Operators viewing as a member see it read-only, with the Plan link only if that member could
  open the Plan page (coordinator, follows existing behaviour).
- ~~The approaching state reads "Nearly used" (coordinator).~~ (replaced by #701)
- #590 (R3-61, 2026-12-02): checked against BIL-02/03 and the plan page: only a quote's first
  send counts, in code too. The meter's label now says so: "Free quotes sent this month".
- #615 (owner, 2026-12-09): the meter counts clients served instead ("Free clients served this
  month"): a client counts once when they get a quote, a visit or an invoice.
- #701 (owner, 2026-12-14, `docs/mockups/app/sidebar-plan-card.html`), replacing "always shown",
  "unlimited plans show the count" and who sees it: Owners and Admins only; on a limited plan the
  meter with Upgrade (amber "N left" and what Pro changes, red with what waits); a trial shows its
  days left and Keep, adding what Free allows in its last 3 days; an unlimited plan shows nothing
  unless a payment failed or a cancellation ends within 7 days. Storage from 80% is unchanged.
