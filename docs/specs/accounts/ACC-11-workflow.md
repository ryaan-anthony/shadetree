---
id: ACC-11
title: Choose your workflow
domain: accounts
milestone: M5
depends_on: [ACC-05, CLI-03, NTF-04]
---
# ACC-11 · Choose your workflow

> Requirements: [02-accounts](../../plans/02-accounts.md) R17

## Summary

Not every service business quotes before the work or takes online requests. An owner says how
they work at setup, and can change it any time: Requests and Quotes can each be switched off,
while Jobs and Invoices are always on. A step that's off disappears from the app without losing
anything, so the app fits the business instead of the other way round.

## User stories

- As an owner who just goes and does the work, I want to skip quotes so the app starts at jobs.
- As an owner, I want to switch quotes back on later and find everything where I left it.

## Acceptance criteria

- [x] After naming the business, one step asks "How do you work?": "Clients ask through a
      request form" and "I send quotes before the work" (both on by default), with Jobs and
      Invoices shown as always on. It can be skipped (the defaults apply).
- [x] Settings has a Workflow group, for Owners and Admins: "How you work" (the same switches,
      any time) and "Automations" (moved from Messages, same address).
- [x] A stage switched off disappears from the menu, Home (its figures, empty-state action, and
      groups once empty), the setup checklist, the tour and new-item buttons. With Quotes off,
      "New job" is the main action and a request's next step is "Create job" (office and
      technicians), with the client, services and photos; with Requests off, the public request
      form stops taking requests and leaves the sitemap.
- [x] Its data is kept; switching it back on restores everything; links to existing records
      still work.
- [x] Automations that start on a switched-off stage are paused, and the automations page says
      why.
- [x] Turning Quotes off with drafts or sent quotes waiting warns with the counts, and doesn't
      block.
- [x] Help: "Choose how you work", and the articles that pointed to Messages → Automations.
- [x] Tests cover each combination, data kept, the warning, paused automations, roles and
      tenancy.
- [x] With Quotes off, no quote wording is left: the tour, the tips, "Price on quote" (shown as
      "Priced on the job" on services, Set your prices, the checklist and the service picker), the new-job
      page, the request page (its next-step line, and its Quotes box unless it has quotes from
      before) (#655).
- [x] With Quotes on, the office can also make a job straight from a request (CLI-04, #655).

## Out of scope

- Plans and pricing speak of clients served (BIL-01, BIL-02, #615).
- Test quotes or invoices to yourself and the checklist past the first send: ACC-05 (#618).

## Decisions

- (owner, 2026-12-09) Automations whose trigger belongs to a switched-off stage pause: none
  start, and runs already scheduled are skipped with the reason. They still count as switched on
  toward the plan's active automations (chosen by Claude with the owner's go-ahead, 2026-12-09).
- (owner, 2026-12-09) Turning Quotes off with quotes waiting warns with the counts, and doesn't
  block. Clients can still open and approve quotes they were sent.
- There's no app-wide search; each list's search belongs to its page, which leaves the menu
  with its stage (chosen by Claude, 2026-12-09).
- #618 (#614's follow-up): "First Client Served" carries the workflow at the time (`workflow`:
  full, no_requests, no_quotes, jobs_only), and the operator funnel splits activation and paid by
  each business's current workflow (chosen by Claude, 2026-12-09).
- #618: with Quotes off, the checklist offers **Send a test invoice to yourself** (owner, 2026-12-09).
- #655: the setup checklist on Home, and its stop in the tour, are for Owners only; Admins don't
  see it (owner's review, 2026-12-12). A completed job without an invoice no longer says "Once
  it's completed".
