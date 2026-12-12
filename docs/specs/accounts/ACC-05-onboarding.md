---
id: ACC-05
title: Guided onboarding
domain: accounts
milestone: M2
depends_on: [CAT-01, CAT-05, QTE-03, QTE-04]
---
# ACC-05 · Guided onboarding

> Requirements: [02-accounts](../../plans/02-accounts.md) R12, R13; vision principle 1

## Summary

Our differentiator is time-to-value: a new owner should send a real quote within ten minutes
of signing up. Guide them through the few things that matter — business basics, industry
starter services, optional branding, and their first quote — with every step skippable.

## User stories

- As a new owner, I want a short checklist that gets me to my first sent quote so that I see
  the value before I invest more time.
- As a busy owner, I want to skip setup and come back later without losing progress.
- As a skeptical owner, I want to see what a quote looks like to my client before entering real
  data.

## Acceptance criteria

- [x] After creating a business, the owner sees a setup checklist: business details, add starter
      services (from industry preset), branding (optional), add a client, create and send a
      first quote. Completed steps tick automatically based on real data.
      *#289: now services, a client and the first quote, with optional steps below (see Decisions).*
- [x] Each step deep-links into the real feature (no duplicate onboarding-only forms) and
      returns to the checklist. *Sending by link stays on the page with the link to copy.*
- [x] The checklist is visible on the dashboard until complete or dismissed; progress persists.
      *Finishing is remembered; each Owner or Admin can hide it for themselves and show it again.*
- [x] Choosing an industry offers to add that industry's starter services in one action.
- [x] A "preview a sample quote" action shows a realistic quote in the client-facing view using
      the business's branding, without creating real client data or counting toward usage.
- [x] Time from sign-up to first quote sent is measured (as a product metric, no PII).
      *`businesses.first_quote_sent_at`, from the business's setup (backfilled);
      `bin/rails onboarding:time_to_first_quote` summarizes it.*
- [x] #618: past the first send: Get a quote approved → Schedule the job → Record a payment (or
      get paid online), counted in "done", each to the next action; a test quote to yourself.
- [x] The existing step-based setup flow is replaced; its onboarding fields are migrated or
      removed. *`onboarding_step` is ignored now and dropped in a later migration; `onboarded_at`
      means the checklist was finished.*

## Out of scope

- Product tours and tips (ACC-08). Importing clients during onboarding (CLI-06 may add a link later).

## Open questions

- ~~Should invited Admins/Technicians see a short role-specific welcome instead?~~ Technicians
  get a one-screen welcome on the dashboard, pointing to their visits (which arrive with M3).

## Decisions

- #621: setup asks "How do you work?" (ACC-11). With Quotes off the quote step becomes Create a
  job → Schedule it → Send the invoice → Record a payment; with Requests off, no request step.
- #618 (owner, 2026-12-09): **Send a test quote to yourself** (Quotes off: a test job and invoice)
  goes only to the member's sign-in email; they answer on the real link. Labelled Test; counts for
  limits, not funnel milestones (Claude). **Archive test client**: one click; anonymised on leaving.
- #289, 2026-11-22: the checklist is four steps on Home: add services and prices, add a client,
  send your first quote, get paid online (Stripe). The business details a quote needs open first
  from the quote step; branding moved out of the checklist (it's in Settings, and ACC-08's tour
  shows it). It stays until all four are done or the member hides it.
- #482: the quote step needs only a phone **or** an email on the business (address and time zone
  no longer gate it), and names what's missing: "Add your phone number or business email first",
  with **Add your phone or email** opening Settings at Contact details. Settings no longer marks
  phone and email "(optional)"; the card says to add one or both so clients can reach you
  (owner, 2026-12-01). The send-time check is QTE-04's (#519).
- #482: **Get paid online** is optional (owner, 2026-12-01).
- #498: an optional step **Take requests online**: **Turn it on** switches the request form on in
  one click; once on, it offers **Copy link**. The form stays off by default (owner, 2026-12-01),
  and the Requests list's header line mentions the form only while it's on.
- #502: an optional step **Set your hours**, opening the hours page (from=setup returns to Home);
  done once weekly hours are set (owner, 2026-12-01).
- #483: while services have no price, the services step says why it's open: "Give at least one
  service a price" (owner, 2026-12-01). Its **Set your prices** opens CAT-05's "Set your prices"
  page with from=setup, so saving or skipping there returns Home. That page lists only services
  with no price, so when every service is priced at $0 the step says "A price of $0 doesn't
  count" and opens the Services list instead.
- Optional steps sit under "Optional, when you're ready", apart from the required three; they
  aren't counted in "N of 3 done" and never hold "setup complete" (the tour and the ops summary).
  Once the three are done the card shows only the optional steps ("You're set up. A few more
  things, when you're ready.") with **Hide**, and goes when they're all done or hidden, so a new
  owner still hears about the request form once (coordinator, 2026-12-01). `onboarded_at` is now
  stamped when every step is done; businesses stamped earlier keep it and see no card again.
- #289 D: My day stays out of the office menu; they reach it from Home (owner, 2026-11-22).
- #589 (2026-12-02): an account without a business always lands on **Name your business** ("Your
  account is ready"); a setup form that fails (no industry, say) says so at the top, marks the
  field and keeps what was typed. Hours aren't pre-ticked (#502 stands): besides the checklist's
  **Set your hours**, the Schedule says "Your hours aren't set" with a link while they're unset.

## Implementation notes

- `SetupChecklist` ticks from real data; `onboarded_at` remembers it finished (one stamped before
  #289 shows Complete). Keep `data-tour="checklist"` and `id="setup-<key>"` (ACC-08). No platform
  Stripe key: no payments step. `/admin/setup` goes to it. #618: `TestClient`, `TestSendGuard`.
