---
id: CLI-08
title: "Clients: faster entry and a fuller list"
domain: clients
milestone: M1
depends_on: [CLI-01, CLI-02]
---
# CLI-08 · Clients: faster entry and a fuller list

> Requirements: [04-clients](../../plans/04-clients.md) R21

## Summary

The owner UI/UX audit of 2026-12-19 found Add client slower than it needs to be:
- The browser can't fill the email, phone or street.
- The address row's "(optional)" labels wrap and push their boxes out of line.
- Country is a bare two-letter box, where Settings has a country select with the country's
  own wording.
- "Send invoices to this email" looks off on a client's only email, though invoices go there
  anyway.
- The Clients list shows one contact per client, and a typo finds nobody (asked below, not
  planned here).

Triage: [owner audit triage](../../audits/owner-ux-audit-triage.md) (C-2b, C-3a to C-3c, C-4a,
C-4d).

## User stories

- As an owner taking a call, I want to add a client in as few keystrokes as possible.
- As an owner, I want the client list to show me how to reach someone.

## Acceptance criteria

- [ ] A property's address uses the country's wording and order, like Settings → Business
      ("State", "ZIP code" in the US), and its boxes line up at 1280 px. At 360 px they stack.
- [ ] Country is chosen from the supported countries, defaulting to the business's.
- [ ] The browser's autofill follows the Open questions for email, phone and address.
- [ ] A client's only email says it gets invoices (see Open questions for how).
- [ ] What the Contact column shows follows the Open questions, at 1280 and 360 px.
- [ ] Edit client behaves the same as Add client.
- [ ] The list never shows another business's clients (cross-tenant test).

## Out of scope

- Address lookup or geocoding (CLI-01 backlog).
- Typo-forgiving search (see Open questions).
- A separate Archived filter: the tab shows once a client is archived (PLT-19).

## Open questions

- Email, phone and street turn autofill off today. Was that on purpose, to stop the owner's own
  details filling a client? If not, turn it on.
- On the only email: tick "Send invoices to this email", or say "Invoices go here" instead?
- Show the primary email under the phone in the Contact column?
- CLI-02 chose substring search at launch, with typo search "later". Is it time? If so, it
  becomes its own spec, apart from these quick fixes.
