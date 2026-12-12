# 09 · Plans & subscription billing

## Purpose

Charge businesses fairly for the value they get, keep a generous free tier sustainable, and do
it without building a billing system. This domain is about *our* revenue — client payments to
businesses are in 07-payments.

## Current state

Nothing implemented. `account_tier` column on users. The original plan specified building
invoice generation, dunning, payment-method storage, proration and financial reporting in-house.

## Requirements

### Plans & entitlements
- **R1** Plans are defined as data (name, monthly/annual price, provider price IDs, limits,
  features) and editable by operators without a deploy. Each business is on exactly one plan.
- **R2** An entitlement check answers two questions anywhere in the app: "is feature X available
  to this business?" and "how much of limit Y remains this period?".
- **R3** The plans (owner, 2026-12-09, #615; Starter retired):

| Plan | Price | Clients served / month | Team members | Locations | Photos and attachments | Notable features |
| --- | --- | --- | --- | --- | --- | --- |
| Free | $0 | 10 | 2 | 1 | 1 GB | Core loop, online payments, "Powered by Shadetree" |
| Pro (Recommended) | $49 / $490 a year | Unlimited | 5 | 1 | 50 GB | Branding removed, message templates, custom roles, up to 10 automations |
| Business | $99 / $990 a year | Unlimited | Unlimited | Unlimited | 150 GB | Unlimited automations, priority support |

  Generated PDFs (quotes, invoices, receipts) never count toward storage; storage is metered
  and enforced by BIL-07 (#625). New businesses get a 14-day Pro trial (BIL-05).

### Usage metering
- **R4** Billable usage (clients served, decided G3 and changed by #615) is counted per business
  per billing period: a client counts once when they get a quote, a visit or an invoice, and it's
  visible to the business ("3 of 10 clients served this month").
- **R5** Free plans reset on calendar month; paid plans reset on their billing cycle.
- **R14** Usage is visible at a glance from every staff page: clients served of the limit and the
  reset date, for the people who look after it.

### Limit enforcement
- **R6** Approaching a limit (e.g. 80%) shows a non-blocking notice. At the limit, the gated
  action (a new client's first quote, visit or invoice) shows an upgrade prompt instead.
- **R7** Limits never interrupt anything a client is doing: approvals, payments, and links for
  already-sent documents always work, even on a lapsed or downgraded account.
- **R8** Downgrading never deletes data; what is above the plan stays, and new work beyond it waits (#616); a Free
  business unused for 6 months is closed (R17).

### Storage
- **R15** Photos and attachments count toward the plan's space; at the cap new uploads stop and
  nothing is deleted. Owners see their use, its trend, and can free space (BIL-07).
- **R16** Each business chooses how long photos and attachments are kept (30 days to 3 years);
  financial records and other documents are never deleted by it (BIL-07).

### Subscriptions
- **R9** Owners upgrade, downgrade, switch monthly/annual, update payment method, view and
  download our invoices, and cancel — via the provider's hosted checkout and billing portal.
- **R10** Subscription state in Shadetree follows the provider's events (created, renewed,
  payment failed, past due, canceled), processed reliably and idempotently.
- **R11** Failed payments: provider handles retries and emails; Shadetree shows a banner, keeps
  the plan through a grace period, then moves the business to Free.
- **R12** Optional free trial of a paid plan for new businesses (length configurable; may be 0).

### Inactive Free accounts
- **R17** A Free business with no activity for 6 months is closed and its data deleted after 30
  days' notice, with reminders and an offer to export; any activity keeps it (owner, 2026-12-09).
  This is the only automatic deletion on Free besides the owner's own attachment retention.

### Operator controls
- **R13** Operators can comp a plan, extend a trial, and apply a coupon (see 10-operator).

## Decisions

| # | Decision | Rationale |
| --- | --- | --- |
| D1 | Use the payment provider's subscription billing, hosted checkout and billing portal. | Invoicing, proration, tax, dunning and card storage are solved problems; avoids PCI scope. |
| D2 | Price on usage (clients served, #615; was quotes sent), not seats. | Matches value, whether or not a business quotes (#621); service pros share logins to dodge seat pricing anyway. |
| D3 | Generous Free plan with the full core loop. | Mission: low-cost platform with a free tier; reduces "SaaS trap" fear. |
| D4 | Limits are soft at the edges and never break client flows. | Trust is the brand; a client hitting an error page costs the business a job. |
| D5 | Plans are data, not code. | Pricing will change often pre-product-market-fit. |

## Specifications

| ID | Title | Milestone | Depends on |
| --- | --- | --- | --- |
| [BIL-01](../specs/billing/BIL-01-plans-entitlements.md) | Plans & entitlements | M5 | ACC-02, PLT-11 |
| [BIL-02](../specs/billing/BIL-02-usage-metering.md) | Usage metering | M5 | BIL-01, QTE-04 |
| [BIL-03](../specs/billing/BIL-03-limit-enforcement.md) | Limit enforcement & upgrade prompts | M5 | BIL-02 |
| [BIL-04](../specs/billing/BIL-04-subscriptions.md) | Subscriptions via hosted checkout | M5 | BIL-01 |
| [BIL-05](../specs/billing/BIL-05-subscription-lifecycle.md) | Trials, failed payments & downgrades | M5 | BIL-04, BIL-03 |
| [BIL-06](../specs/billing/BIL-06-quota-meter.md) | Quota meter | M6 | BIL-03, BIL-05 |
| [BIL-07](../specs/billing/BIL-07-storage.md) | Storage caps, retention and the Storage page | M5 | BIL-01, BIL-03 |
| [BIL-08](../specs/billing/BIL-08-inactive-free-accounts.md) | Inactive Free accounts | M5 | BIL-05, OPS-04 |

## Backlog (M6)

- Referral program ("give a month, get a month").
- Affiliate/reseller program and white-label agency plans.
- Metered SMS add-on billing.
- Platform fee on client payments (if chosen).
- Annual-plan discount experiments.

## Open questions

1. ~~**Usage metric (G3):** quotes sent vs jobs booked vs invoices paid.~~ Decided: clients
   served (owner, 2026-12-09, #615; first quotes sent), with upgrades only and no overage pricing.
2. ~~Exact prices and limits?~~ Decided (owner, 2026-12-09): see R3.
3. Platform fee on client card payments (e.g. 0.5–1% on Free only) as a revenue line instead of
   or in addition to subscriptions?
4. ~~Trial?~~ Decided: a 14-day Pro trial with no card, and calls to action that say so (#615).
5. Sales tax/VAT on our subscriptions — use provider tax calculation? Recommend yes.
