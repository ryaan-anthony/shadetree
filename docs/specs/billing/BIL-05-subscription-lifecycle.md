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

## Follow-ups

- Trial / Past due and billing history on the OPS-02 directory: *done; payment-account status is PAY-03.*
- #617: the funnel's "Extended" trial outcome and the runbook's "The funnel", once #630 lands.

## Out of scope

- Dunning emails (provider handles retries and payment-failure emails).
- Win-back campaigns (backlog).

## Decisions

- A 14-day Pro trial without a card, and 7 days' grace after the first failed renewal (owner
  accepted the recommendations). Both are settings: `TRIAL_DAYS` (0 turns trials off),
  `TRIAL_PLAN`, `BILLING_GRACE_DAYS`.
- Every new business starts the trial; a trialing business counts toward the three free
  businesses per owner.
- Every new business gets the trial, even when one person signs up again with another address:
  nothing more is done about repeat trials for now; operators watch trial sign-ups in the business
  directory and act if a pattern appears (owner, 2026-12-01, #517). The loss is small, and every
  measure risks getting in a real new owner's way.
- A smaller team size applies when the plan changes, with no grace period, the same for a paid
  downgrade, a cancelled plan ending and a trial ending on Free (#579, owner, 2026-12-02):
  pending invitations that don't fit are withdrawn (the oldest keep their places; each invitee is
  emailed), then the most recently joined members are deactivated, never an Owner, their open
  visits left unassigned; the Owners get the list. Settings → Plan warns beforehand who a smaller
  plan (or the trial's end) would deactivate, and that the owner can deactivate others first.
- Owners can't leave the trial early; Settings → Plan says Free starts by itself (owner, 2026-12-01).
- What changes at the trial's end is one list built from the plans' limits and features, with the
  business's numbers, in both reminders, the last-3-days banner ("Keep Pro", "See plans"), Settings
  → Plan, the moved-to-Free email (as what changed) and the pricing FAQ; calm, no countdown (#616).
- #617 (owner, 2026-12-09): tips at 9 am business time, once each, none after subscribing or a day late:
  day 1 before a first client served, day 7 with the work so far (by workflow) and an untried feature;
  "Stop these tips" (NTF-01). "Add 7 days": once, while trialing and open, after a first client served,
  via a confirm page; refused with a live subscription, open Checkouts expired first; moves when a
  card added in the trial is first charged; "Trial Extended" event (MKT-04). "Keep Pro" picks the cycle.

## Implementation notes

- `Billing::PlanResolver` works the plan out in one order: a live Stripe subscription (to the
  end of a cancelled period; while past due, until the grace period from
  `subscriptions.past_due_since` ends), an operator's comp (until its end date), the trial, Free.
  It keeps `businesses.billing_status` and `billing_check_at`; `BillingChecksJob` (hourly) re-resolves
  businesses that are due and sends trial reminders (3 days and 1 day before, once each,
  `Billing::TrialReminders`) and tips (`Billing::TrialTips`); `Billing::TrialExtension` (#617).
- A move to Free is in the billing history with its reason and emailed to each Owner
  (`BillingMailer#moved_to_free`); BIL-03's rules apply and nothing is deleted (a Free business unused for 6 months from its move to Free is closed after 30 days' notice, BIL-08, #626). Paying again
  (Stripe's retry, or a new Checkout) restores the plan as soon as the event or return arrives.
- Owners see the trial's days left and a failing renewal on Settings → Plan ("Update payment
  method") and a banner on every page while past due and in a trial's last three days.
- Operators (OPS-04): comp a plan with an optional end date (refused with a live subscription,
  which always decides the plan), set a trial's end, apply a Stripe coupon; each needs a reason and
  a recent code, is audited and in the billing history. The directory filters Trial and Past due.
- Subscribing during a trial with 48 hours or more left keeps billing until the trial's end.
  Reminders go out from 9 am business time; grace starts at the invoice's first failed attempt;
  emails are queued after the business's lock commits; the hourly check re-cancels a closed
  business's live subscription. The migration keeps a paid plan set before billing as a comp.
- Dev seeds: the demo business's subscription sets its status; new businesses start the trial.
- Tests: `test/models/billing/`, `test/integration/ops/billing_actions_test.rb`,
  `test/integration/admin/billing_test.rb` and `trial_extension_test.rb`.
