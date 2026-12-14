---
id: MKT-01
title: Marketing site refresh
domain: marketing
milestone: M5
depends_on: [PLT-05, BIL-01]
---
# MKT-01 · Marketing site refresh

> Requirements: [11-marketing](../../plans/11-marketing.md) R1–R4, R10

## Summary

Rework the existing marketing pages around the new positioning: simple, affordable quoting,
scheduling and payments for small service crews, free to start. One clear call to action, real
product screenshots, and pricing that can never drift from what the app enforces.

## User stories

- As a skeptical lawn-care owner, I want to understand in five seconds what this does and that
  I can start free.
- As a prospect comparing tools, I want honest pricing with no "contact sales".

## Acceptance criteria

- [x] Home page: headline and subhead on the core loop, a visual of quote → approve → schedule →
      paid, who it's for (industries), a pricing teaser, and a single primary CTA ("Start free")
      repeated at natural points.
- [x] Features page covers quoting, client approval, scheduling and technician view, invoicing
      and payments, with real screenshots from the product (not mockups).
- [x] Pricing page renders plans, prices, limits and features from plan data (BIL-01) and
      includes an FAQ (limits, what happens at the limit, cancellation, data export).
- [x] About page tells why Shadetree exists and what it promises (the founder's story was removed 2026-12-12); contact page is kept (MKT-02).
- [x] Navigation and footer are consistent; footer links to legal pages (MKT-03).
- [x] No fabricated metrics, logos or testimonials; placeholders are removed.
- [x] All pages use the marketing layout (PLT-05) and work at 360 px.
- [x] Copy is reviewed for plain language; system tests cover page rendering and CTA paths.

## Out of scope

- SEO metadata and analytics (MKT-04). Industry pages, blog (backlog); help center (OPS-06).

## Decisions

- **Name and domain**: Shadetree, getshadetree.com (G8 settled). **Copy is drafted in the PRs**
  and screenshots taken from seeded data (recommendation accepted, M5 planning).
- **Brand** (owner, 2026-11-21): "Shadetree", one word, lower-case t, everywhere. Wordmark: "Shade"
  in green #059669, "tree" in ink on light or white on dark (footer, sidebar); `BrandHelper`,
  shown in `/styleguide` and `docs/mockups/design-system.html`. Client pages stay business-branded.
  Green is 3.77:1 on white, 4.96:1 on navy: a logotype is exempt (WCAG 1.4.3), and large in the nav.
  Owner, 2026-11-21: under 14px it's one colour (`size: :small`); "tree"'s black is ink #0f172a.
- **The site only promises what's built.** Online card payments (PAY-03/04) and automatic
  follow-ups (NTF-04) aren't mentioned until they ship; plans aren't described as "never per
  seat" because they limit team members.

## Implementation notes

Part 1 (layout and home):
- One navigation (logo, How it works, Features, Pricing, About, Sign in, Start free) that folds
  into a script-free menu on phones, and one footer (Product, Company, Legal). The old top bar
  and its language picker, which did nothing, are gone.
- Home follows `docs/mockups/marketing/home.html`: the loop as the headline, the product doing
  it (drawn in the app's own styles), the industries from `config/industries.yml`, the four
  steps, quotes and crew sections, a pricing teaser from `Plan.listed` (prices and quotas can't
  drift: `MarketingHelper`), three promises, and a closing "Start free" box that carries the
  email into sign-up.

Part 2 (Features and About):
- Features: quoting, client approval, scheduling, the crew's phone and invoicing, each beside a
  real screenshot in `app/assets/images/marketing/` (WebP, each under 120 KB, sized and lazily
  loaded, with alt text that says what's on screen). They were taken from the development seeds
  (Oakline Lawn & Landscape) with headless Chrome at 2x: staff screens at 1280×820 with the
  sidebar cropped, client and technician screens at 390×844. Retake them the same way from
  staging before launch, keeping the file names.
- About: why Shadetree exists and the six promises it keeps (from `docs/plans/00-vision.md`),
  with no stock photos. (A "Who builds it" founder's story was removed at the owner's request on
  2026-12-12; the page names no team.)

Part 3 (Pricing):
- Every listed plan from `Plan.listed`, in order: price (monthly or yearly, script-free switch),
  clients served a month, team members, storage, and the features it adds over the plan before;
  unbuilt ones say "Coming soon" (`MarketingHelper::COMING_SOON`). Pro is badged "Recommended"
  (#615). Calls to action are trial-first, on each plan's own button ("Try Pro free for 14 days";
  "Start free" with no trial), with the two promises and one payback line; there is no separate
  button below the plans. The yearly view leads with the year's price ("$190 / year") and gives the
  monthly figure rounded ("billed yearly, about $16 a month"). The billing fine print is one
  paragraph: trial, upgrading, renewal and cancelling, currency and tax, and a link to the Terms.
  A plan with no yearly price shows its monthly price either way.
- FAQ: what counts as a client served, what happens at the limit (BIL-03's behavior: clients
  already served keep working; a new client's first quote, visit or invoice waits until the reset
  at the next period, the 1st on Free or the billing date on paid), storage, people per
  plan, cancelling (no contract or fee; downgrades are BIL-04's), and taking your data (INS-02). The old pricing page's
  invented tiers, toggle script and comparison table are gone, as is its test.

QA #274: our 400/404/406/422/429/500 are static `public/` files (shown when the app can't run),
with skip link and landmarks; `/security`, `/help` redirect; the hero quote is text, with its tax.

## Open questions

- None.
