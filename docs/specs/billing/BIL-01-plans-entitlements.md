---
id: BIL-01
title: Plans & entitlements
domain: billing
milestone: M5
depends_on: [ACC-02, PLT-11]
---
# BIL-01 · Plans & entitlements

> Requirements: [09-billing](../../plans/09-billing.md) R1, R2, R3

## Summary

Define what each plan includes — prices, usage limits and features — as data that operators can
change without a deploy, and give the whole app one way to ask "can this business do X?" and
"how much of Y do they have left?". Every business starts on Free.

## User stories

- As the operator, I want to change the Free plan's clients-served limit without shipping code.
- As a developer, I want a single, simple check for features and limits so that gating is
  consistent everywhere.
- As an owner, I want to see what plan I'm on and what it includes.

## Acceptance criteria

- [x] Plans exist as data with: name, description, public/hidden, monthly and annual price
      display values, billing-provider price references, limits (e.g. clients served per period,
      team members, photo storage) and feature switches (e.g. remove "Powered by", SMS).
- [x] Every business has exactly one current plan; new businesses get the default (Free) plan;
      existing businesses are migrated to Free.
- [x] A single entitlement check answers feature availability and remaining limit for the
      current business; it is usable in views, actions, jobs and emails, and is cheap to call.
- [x] "Unlimited" is representable; per-business overrides (comped limits) are supported.
- [x] Settings → Plan shows the current plan, its limits and features, and a comparison with
      other public plans.
- [x] Existing gated behavior is wired to entitlements: "Powered by Shadetree" (CAT-02) and
      team member limit (ACC-03 invitations).
- [x] Plans are seeded in every environment; operators can edit them via console/command until
      the operator console exists.
- [x] Tests cover default plan, overrides, unlimited, and each wired gate.

## Out of scope

- Counting usage (BIL-02), enforcement UX (BIL-03), payment (BIL-04). Marketing pricing page
  (MKT-01 consumes this data).

## Decisions

- (owner, 2026-12-09, #615) The plans: **Free** ($0: 10 clients served a month, 2 people, 1
  location, "Powered by Shadetree" shown, 1 GB of photos and attachments), **Pro** ($49 / $490 a
  year, badged "Recommended": unlimited clients, 5 people, 1 location, branding removed,
  editable message templates, custom roles, up to 10 active automations, 50 GB) and **Business**
  ($99 / $990: unlimited clients and people, unlimited locations and automations, priority
  support, 150 GB). Generated PDFs never count toward storage, on any plan; storage is metered
  and enforced by BIL-07 (#625). Quotes, jobs, invoices, visits and payments are
  never metered on Pro or Business.
- (#615) Starter is retired: hidden, so it's no longer listed, compared or offered. A business
  still on it (staging and demo data only) keeps working on it until it changes plan, as with any
  hidden plan (BIL-04: its own interval switch stays open, Checkout offers it nobody else, and
  `stripe:sync_plans` never creates a hidden plan's product).

- Limits are per business, plus a cap of three businesses on a free plan per owner.
- The team size counts everyone with access, the owner included, plus pending invitations; it's
  checked on inviting, on resending an expired invitation and on reactivating a member. An
  invitation sent before a downgrade can still be accepted, and nobody is ever removed.
- On a plan without "More than one location", Settings → Plan explains the feature in one
  sentence with a link to its help article, and opening the Locations address says the plan
  doesn't include it instead of a silent redirect. A business on a plan with it, or with a
  second location already, sees no change (#513).
- (owner, 2026-12-14, round 2, replacing the first round) Plan page as `docs/mockups/app/plan-v2.html`:
  one status line, then the plans as cards on the first screen (monthly first), a smaller plan's
  card saying only what would change for this business, one line of terms; no usage strip (Team,
  Automations and Storage show theirs; Free's client count is in the status line) and no table.
  Billing is its own tab for any business with a billing history.

## Implementation notes

- `Plan` (platform-wide): key, name, description, public, default, position, monthly and annual
  prices, provider price references, `limits` and `features` (JSON by key; a missing limit is
  unlimited). `db/seeds/plans.yml` holds Free, Pro and Business (#615); `Plan.sync!` (every
  `db:seed` and `db:prepare`) adds missing plans and never overwrites edits, except that on
  staging every deploy re-applies the seed (owner, 2026-12-12: staging's data isn't kept).
- Each business has a `plan` (the default, Free, when created; the migration moved existing
  businesses to Free) and `plan_overrides` for comped limits or features.
- `Entitlements.for(business)` (also `business.entitlements`): `feature?`, `limit`,
  `unlimited?`, `used`, `remaining`, `within?(adding:)`. Unknown keys raise, so a typo can't
  silently gate. Clients served count the usage period (BIL-02). `storage_bytes` is a limit
  in bytes, shown as a size ("1 GB"), used as BIL-07 counts it.
- Gates wired: "Powered by Shadetree" on client pages and emails (`remove_powered_by`); team
  size (above); free businesses per owner (a Business validation on create, counted with the
  owner's row locked). A business's `plan_overrides` and a plan's limits and features are
  validated (known keys, whole numbers or unlimited, features true or false).
- Operators: `bin/rails plans:list`, `plans:set PLAN= LIMIT=|FEATURE=|FIELD= VALUE=`,
  `plans:comp BUSINESS= LIMIT=|FEATURE= VALUE=` (or `CLEAR=1`), `plans:sync`.
- #495, #615: the Plan page says what counts: a client counts once when they get a quote, a visit
  or an invoice, however many; requests, and payments on invoices already sent, never count. The sidebar meter links here.
- #615: a migration (plain SQL) dropped the retired `quotes_sent` key from plans and overrides,
  gave Free 10 clients served and hid Starter; `OVERWRITE=1 bin/rails plans:sync` re-applies
  `db/seeds/plans.yml` to an existing environment.
