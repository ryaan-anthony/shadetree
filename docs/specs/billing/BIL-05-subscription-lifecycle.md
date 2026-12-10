---
id: BIL-05
title: Trials, failed payments & downgrades
domain: billing
milestone: M5
depends_on: [BIL-04, BIL-03]
---
# BIL-05 · Trials, failed payments & downgrades

> Requirements: [09-billing](../../plans/09-billing.md) R8, R11, R12

## Summary

Handle the edges of a subscription gracefully: an optional free trial of a paid plan, cards
that fail, and businesses that cancel or lapse. Owners should always know where they stand, and
nobody loses data because a card expired.

## User stories

- As a new owner, I want to try paid features without entering a card.
- As an owner whose card failed, I want a clear warning and time to fix it.
- As an owner who cancels, I want to keep my data and continue on Free.

## Acceptance criteria

- [x] New businesses can start with a trial of a configured paid plan (length configurable,
      0 disables); trial status and days remaining are visible; reminders are emailed before it
      ends; at the end without payment the business moves to Free.
- [x] When a renewal payment fails, Owners see a persistent banner with a link to update
      payment; the plan continues through a configurable grace period while the provider
      retries.
- [x] If the subscription ends (canceled or unpaid after grace), the business moves to Free at
      the end of the paid period; Owners are emailed; limits and features follow BIL-03
      downgrade rules; nothing is deleted.
- [x] Reactivating (paying again) restores the paid plan immediately.
- [x] All transitions are driven by provider events or scheduled checks, are idempotent, and are
      recorded in a per-business billing history visible to operators.
- [x] Tests cover trial expiry, grace, downgrade at period end, reactivation and duplicate
      events.
- [x] Trial tips to Owners (day 1 and mid-trial, stoppable) and a once-only self-serve 7-day
      extension for an active business, the reminders following the new date (#617).

## Follow-ups

- Add Trial / Past due / payment-account status and billing history to the OPS-02 directory
  and business page. *Done here except the payment-account status (PAY-03).*

## Out of scope

- Dunning emails (provider handles retries and payment-failure emails).
- Win-back campaigns (backlog).

## Decisions

- A 14-day Pro trial without a card, and 7 days' grace after the first failed renewal (owner
  accepted the recommendations). Both are settings: `TRIAL_DAYS` (0 turns trials off),
  `TRIAL_PLAN`, `BILLING_GRACE_DAYS`.
- Every new business starts the trial; a trialing one counts toward the three free per owner.
- Repeat trials (one person, another address) aren't prevented: operators watch trial sign-ups
  and act if a pattern appears; every measure risks a real new owner (owner, 2026-12-01, #517).
- A smaller team size applies when the plan changes, no grace period (#579, owner, 2026-12-02):
  invitations that don't fit are withdrawn (oldest kept, invitees emailed), then the most recently
  joined deactivated, never an Owner, their visits unassigned; Owners get the list. Settings → Plan
  warns beforehand who would go, and that the owner can deactivate others first.
- Owners can't leave the trial early; Settings → Plan says Free starts by itself (owner, 2026-12-01).
- What changes at the trial's end is one list built from the plans' limits and features, with the
  business's numbers, in both reminders, the last-3-days banner ("Keep Pro", "See plans"), Settings
  → Plan, the moved-to-Free email (as what changed) and the pricing FAQ; calm, no countdown (#616).
- #617 (owner, 2026-12-09): tips at 9 am business time, once each, none after subscribing or a day
  late: day 1 only before a first client is served (the checklist's steps), day 7 with the work so
  far (by workflow: no quote figures with Quotes off) and one untried feature of the trial's plan;
  "Stop these tips" (NTF-01). "Add 7 days": once per business, while trialing and open, after a
  first client served (#615's meter); Plan page or the 3-day email, via a confirm page; its own
  history entry and "Trial Extended" event (MKT-04). "Keep Pro" picks Pro and the monthly cycle.

## Implementation notes

- `Billing::PlanResolver` works the plan out in one order: a live Stripe subscription (to the
  end of a cancelled period; while past due, until the grace period from
  `subscriptions.past_due_since` ends), an operator's comp (until its end date), the trial, Free. It keeps `businesses.billing_status` (free, trialing, active, past_due, comped) and
  `billing_check_at`; `BillingChecksJob` (hourly) re-resolves businesses that are due and sends
  trial reminders (3 days and 1 day before, once each, `Billing::TrialReminders`) and tips
  (`Billing::TrialTips`); the extension is `Billing::TrialExtension` (#617).
- A move to Free is in the billing history with its reason and emailed to each Owner
  (`BillingMailer#moved_to_free`); BIL-03's rules apply and nothing is deleted. Paying again
  (Stripe's retry, or a new Checkout) restores the plan as soon as the event or return arrives.
- Owners see the trial's days left and a failing renewal on Settings → Plan ("Update payment
  method") and a banner on every page while past due and in a trial's last three days.
- Operators (OPS-04): comp a plan with an optional end date (refused while there's a live
  subscription: a live subscription always decides the plan), set a trial's end, apply a
  Stripe coupon or promotion code; each needs a reason and a recent code, is audited and in the
  billing history. The directory filters Trial and Past due (OPS-02).
- Subscribing during a trial with 48 hours or more left keeps billing until the trial's end.
  Reminders go out from 9 am business time; the grace period starts at the invoice's first
  failed attempt; emails are queued after the business's lock commits; the hourly check
  re-cancels a closed business's live subscription. The migration keeps a paid plan set before
  billing as a comp with no end date.
- Dev seeds: the demo business's subscription sets its status; new businesses start the trial.
- Tests: `test/models/billing/` (lifecycle, trial tips, trial extension),
  `test/integration/ops/billing_actions_test.rb`, `test/integration/admin/billing_test.rb`.
