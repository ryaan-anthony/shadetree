# 0035. A refund is its own entry, and only a person's decision changes what's due

- **Status:** Accepted
- **Date:** 2026-12-22
- **Specs:** PAY-09 (PAY-04, PAY-05, PAY-07, QTE-09)

## Context

A refund lowered what counted as paid, so a paid invoice became unpaid even when the money was owed
back, and a cash refund meant editing the payment. The quote never knew. The owner's rules: a refund
never marks an invoice paid or changes a quote by itself, and a wrong one can be put right without
hiding what happened.

## Options considered

1. **Leave the invoice paid after any refund.** Simple, but wrong when they still owe it.
2. **Match a refund to what the quote owes.** Saves a click, but guesses. The owner said no.
3. **Refunds and decisions as entries; what's due worked out from them.** More to keep, nothing lost.

## Decision

Option 3. A `Refund` belongs to a payment; a `RefundDecision` says what it, or part of it, was for.
Neither is edited: a decision is reversed and replaced, and a refund that failed is marked. Due is
total − credits for refunds owed back − (collected − refunded). A reported refund nobody has decided is
held back from what's due and from reminders. The invoice stores the sums, set under its lock in one
place, so lists and badges stay one query.

## Consequences

- Every screen and list reads the same balance, and the random walk checks it from the entries.
- Reminders keep a round per invoice, so money due again can be chased again.
- Notices from the provider can come late, twice or out of order, so each one fetches the payment's
  refunds by id. That needs read access to refunds if the platform's key is a restricted one.
- **Cost:** none.
