---
id: BIL-02
title: Usage metering
domain: billing
milestone: M5
depends_on: [BIL-01, QTE-04]
---
# BIL-02 · Usage metering

> Requirements: [09-billing](../../plans/09-billing.md) R4, R5

## Summary

Count billable usage — clients served (#615) — accurately per business per billing period, and show it to
the owner plainly. Accuracy and transparency matter more than sophistication: owners must trust
the number they're charged on.

## User stories

- As an owner on the Free plan, I want to see "3 of 10 clients served this month" so that there
  are no surprises.
- As the operator, I want reliable usage numbers per business for support and pricing decisions.

## Acceptance criteria

- [x] Each billable event (a quote's first send, per QTE-04; a visit scheduled, JOB-02; an
      invoice's first send, PAY-02) is recorded exactly once, even with retries, resends and
      concurrent requests, and a client counts once per period however many they get (#615).
- [x] Usage periods: calendar month (business time zone) for Free; the subscription's billing
      cycle for paid plans; the current period's usage and reset date are queryable.
- [x] Owners/Admins see current usage vs limit in Settings → Plan and in a compact indicator
      near the quote and invoice send actions and on the dashboard summary (INS-01).
- [x] Historical usage per period is retained (at least 24 months) and visible to operators.
- [x] Changing plans mid-period keeps the period's usage and applies the new limit.
- [x] Usage counting does not slow down sending (measured).
- [x] Tests cover idempotency, period boundaries (time zones, month lengths), plan changes and
      tenancy.

## Out of scope

- Storage use, counted as files come and go rather than per period (BIL-07).
- Blocking at the limit (BIL-03). Reporting usage to the billing provider for metered charges
  (backlog — only needed if overage pricing is adopted).

## Decisions

- The billable metric is clients served (owner, 2026-12-09, #615; it replaced quotes sent,
  because quotes are optional, #621): the distinct clients with a quote sent, a visit scheduled
  or an invoice sent in the period. Requests, and payments on invoices already sent, never count;
  a draft paid on the spot is sent by the payment, so it counts. What waits at the limit is BIL-03's.
  Change orders (QTE-10) never count: they amend work the client already agreed to.
- Existing data at the change: quote events got their client, and invoices already sent and
  visits already booked were recorded as of when they were sent or booked, so the first period's
  count is right from the deploy.
- No overage pricing: plan upgrades only.

## Implementation notes

- `UsageEvent` records each quote's first send, each visit booked and each invoice's first send
  exactly once (a unique index on the subject), with its client; `UsagePeriod#clients_served`
  counts the distinct clients and `#served?(client)` says whether one already counts. `UsagePeriod.for(business)` gives the period: the calendar month in the business's
  time zone on a free plan, or monthly from `businesses.billing_cycle_anchor` on a paid plan
  (BIL-04 sets it; an anchor on the 31st renews on the last day of shorter months). It answers
  `range`, `resets_on`, `clients_served` (one count on the `(business, occurred_at, client)` index) and
  `history` (as many periods back as asked; events are never deleted).
- `Entitlements#used(:clients_served)` counts the current period, so changing plan mid-period
  keeps the usage and applies the new limit.
- Shown on Settings → Plan on Free (with the reset date; round 2, 2026-12-14), beside Send in the quote builder and on the
  send page for a quote's first send (not a revision's), and in the dashboard's summary ("3 of
  10", labelled month or billing period); only when the plan has a limit.
- Speed: the send path doesn't change (the usage event was already one insert in `mark_sent!`,
  QTE-04); the count is read only on pages, as one index-only query (a test checks one query).
- Operators: `bin/rails usage:history BUSINESS=<uid>` (24 periods).
- #289: usage is worded as what it is wherever it shows: "Served 1 of your 10 free clients this
  month".
