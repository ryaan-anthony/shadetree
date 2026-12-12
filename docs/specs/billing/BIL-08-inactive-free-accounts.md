---
id: BIL-08
title: Inactive Free accounts
domain: billing
milestone: M5
depends_on: [BIL-05, OPS-04]
---
# BIL-08 · Inactive Free accounts

> Requirements: [09-billing](../../plans/09-billing.md) R17

## Summary

A Free business nobody has used for 6 months is closed and its data deleted, after 30 days'
notice with an offer to export. Any activity keeps it. This keeps the free tier's costs in
check without surprising anyone: it is the only way Free data is ever deleted automatically
(apart from the owner's own retention policy for attachments).

## User stories

- As an owner who stopped using Shadetree, I want fair warning and a copy of my data before
  anything is deleted.
- As an owner who is still around, I want one sign-in to be enough to keep my business.
- As an operator, I want to see which businesses are about to close and step in when asked.

## Acceptance criteria

- [x] Activity is any team member using the app, or a client paying an invoice; emails going out
      on their own don't count. Only Free businesses qualify: never paid, trialing or comped
      ones, nor suspended ones or ones under an operator's review. A business that moves from a
      paid plan (or a trial) to Free starts its 6 months from the move.
- [x] After 6 months without activity every Owner is emailed: the closing date (30 days on), what
      will be deleted, a link to sign in and keep it, and a link to export the data.
- [x] Reminders go 7 days and 1 day before; every email goes at a sensible hour in the business's
      time zone. A business never closes less than a day after its last reminder: a late one moves
      the date.
- [x] Any activity calls the closure off; the Owners are emailed that the business stays open,
      and whoever signed in is told so on screen (signing in is all it takes, even if they stop at
      new Terms to accept).
- [x] On the date the business is fully deleted, as an operator's deletion is (payment account
      released, files removed); Owners get a last email; their own accounts stay.
- [x] The operator console lists scheduled closures with their dates; operators can postpone one
      by 30 days or call it off, with a reason; each step is in the audit log.
- [x] Help article: "What happens to an inactive free account".
- [x] Tests cover the activity definition, eligibility, timing in the business's time zone, a
      sign-in calling it off, postpone and cancel, deletion on the date, the emails, missed checks
      and an hourly check that can run twice without doing anything twice.

## Out of scope

- The Terms and Privacy wording (#629).
- Closing inactive paid businesses (they're paying), and deleting user accounts.

## Decisions

- The 6 months, 30 days' notice and 7- and 1-day reminders, and deleting only this way on Free
  (owner, 2026-12-09, #626).
- Notice, reminders and closing go at 9 am on the business's clock (as trial reminders do), the
  first 9 am after the 6 months are up; the closing date is 30 local days after the notice.
- An operator viewing the app as a member isn't activity. Businesses with limits or features an
  operator set for them, ones already scheduled for an operator's deletion, closed ones and ones
  past due are left alone too.
- Calling a closure off (activity or an operator) starts the 6 months again from that moment.
  Postponing moves the date 30 days and sends the reminders again before the new date; it
  doesn't email the Owners by itself.
- Someone signed in to another business who follows the email's link is asked to open this one
  (the switch counts as using it). A link to a business that's gone shows a plain "isn't
  available" page.
- No in-app banner: using the app is what keeps the business, so nobody would ever see one; the
  emails carry the date, and the toast and email confirm it stays (#633 review).
- If the check doesn't run for a while, the last reminder goes when it next runs and the date
  moves to 9 am at least a day later; a step is recorded only once its emails are queued.

## Implementation notes

- `InactiveClosure` (rules, timing, steps), `InactiveBusinessesJob` (hourly, minute 47),
  `InactiveClosureMailer`; columns `businesses.inactivity_*`. A member's request keeps it at once
  (`BusinessContext`); a payment does at the next hourly check. `Ops::InactiveClosuresController`
  ("Inactive closures" in the console). Tests: `test/models/inactive_closure_test.rb`,
  `test/integration/inactive_closures_test.rb`.
