---
id: BIL-03
title: Limit enforcement & upgrade prompts
domain: billing
milestone: M5
depends_on: [BIL-02]
---
# BIL-03 · Limit enforcement & upgrade prompts

> Requirements: [09-billing](../../plans/09-billing.md) R6, R7, R8; vision principle 6

## Summary

When a business reaches a plan limit, explain it kindly and offer an upgrade at the moment it
matters — without ever breaking something a client is in the middle of. Honest, predictable
limits are part of the brand.

## User stories

- As an owner nearing my limit, I want a heads-up before I'm blocked.
- As an owner at my limit, I want to understand what happened and upgrade in one step.
- As a client, I never want to see an error because the business hit a plan limit.

## Acceptance criteria

- [x] At a configurable threshold (default 80%), Owners/Admins see a non-blocking notice with
      usage and reset date.
- [x] At the limit, new work for a client not yet served (see Decisions) is replaced by an
      explanation and upgrade prompt (Owners get a link; Admins are told to ask the Owner);
      follow-on work and clients already served keep working (#615). Drafts still save.
- [x] Client-facing flows always work regardless of plan state: viewing, approving and paying
      previously sent documents; visit pages; the request form (submissions still accepted).
- [x] Member limit: inviting beyond the plan's member limit shows an upgrade prompt. A downgrade
      brings the team within the new limit (BIL-05, #579), and while a business is still over
      it, sending new quotes and booking new visits wait.
- [x] Feature switches (e.g. hiding "Powered by Shadetree") revert gracefully on downgrade; no
      data is deleted; over-limit content stays, and new work beyond the limit waits (#616).
- [x] All prompts link to the upgrade flow — Settings → Plan for now; BIL-04 turns that page into checkout. Prompt copy is reviewed and consistent.
- [x] Tests cover thresholds, at-limit behavior per role, client flows unaffected, and downgrade.

## Out of scope

- Payment and plan change itself (BIL-04). Overage billing (not planned). Storage's cap (BIL-07).

## Decisions

- No grace at the limit (owner, 2026-11-22): new work waits for the reset or a bigger plan.
- (owner, 2026-12-09, #615) The limit is clients served. At it only starting something new for a
  client not served that month waits: a quote's first send, a job's first booking when it isn't
  from a quote, or an invoice tied to no job or quote (sent, or paid on the spot). Follow-on work
  never waits but still counts (owner, review of #632): an approved quote's job, more visits or a
  restored one on a booked job, invoicing a job or quote, series and automation sends. Requests,
  payments on sent invoices and change orders (QTE-10, never counted) are never blocked.
- Resends and revisions of quotes already sent still go out at or over the limit and never
  count; the owner declined a guard on revisions (2026-11-22).
- Pending invitations keep counting toward the team size, and the Team page shows it; the
  sidebar meter (BIL-06) stays one count, now clients served (#499, #615) (owner, 2026-12-01).
- Over the team limit (#579, owner, 2026-12-02): whenever active members plus pending invitations
  exceed it, new quotes can't be sent and new visits can't be booked. Reminders, visits already
  booked, a visit in progress, completing and invoicing jobs and payments keep working; a quote
  sent before is still approved and its job made, with booking held and the reason on the job.
  A recurring quote's series keeps booking what the client agreed to, and change orders (QTE-10)
  still go out, as they amend an approved quote like a resend. Restoring a cancelled visit waits. Automations that would
  send a quote (none yet) leave it a draft logged "Held: over your plan's team limit". A banner
  says how to fix it; deactivating someone or upgrading clears it at once, and an upgrade never
  reactivates anyone. Operators see these businesses on the console's home (seats used against
  the limit, days over, drafts held).

## Implementation notes

- `Entitlements#client_serving` answers `:ok`, `:approaching` (from `USAGE_WARNING_PERCENT`,
  default 80, and always when one is left, so limits of 1–4 still warn before the block) or
  `:blocked` (at or over the limit; with no grace there's no separate "at the limit" state), and
  `can_serve?(client)` is true for a client already served this period. Checked
  (`ClientAllowance`) on a quote's first send (both email and link), booking visits, and an
  invoice's first send; resends and revisions of documents already sent never count, and drafts
  always save. The refusal's toast carries "See plans" for anyone with billing.
- One notice (`admin/usage/_limit_notice`) on the quote builder, the quote and invoice send pages
  (where the send options give way to the notice and a "Back" button when blocked), the job page
  and the dashboard, never for a client already served: usage, the reset date, and
  "See plans" for anyone who can manage billing (Settings → Plan, which BIL-04 turns into checkout) or "Ask <owner>"
  for others. Approaching, it says how many are left ("You can serve 2 more"); blocked, it gives
  the real count when a downgrade left the business over the limit.
- The notice's plan link deliberately follows the billing permission (who can change the plan),
  not business settings as BIL-06's meter does: the notice is an upgrade prompt, the meter a
  view of usage.
- Team size: "Invite someone" shows the places used ("7 of 10 people on your plan (2 invited,
  not yet joined)") and "1 place left" before the limit; the Members card counts joined and
  invited people separately. At the limit the team page shows the same kind of prompt instead
  of the invite form (BIL-01 enforces it): "See bigger plans" for anyone with billing, "Ask
  <owner>" for others, and, with pending invitations, that revoking one frees a place (#499).
  The freeze checks `Entitlements#over_team_limit?` (`TeamLimit`) on the quote send (again under
  the business lock) and on booking visits.
- Nothing client-facing checks entitlements: sent quotes and invoices stay viewable, approvable
  and payable, and the request form keeps working (tested over the limit).
- The count is claimed inside the send transaction under a row lock on the business, so two
  first sends at the boundary can't both take the last one.
- A downgrade turns features off ("Powered by" returns) and deletes nothing: edited messages keep
  sending (NTF-03), custom roles stay with their members (ACC-07), automations over a lower limit
  pause and locations beyond one become inactive (#616, #622, BIL-05).
