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
- The browser can't fill the email, phone or street (on purpose, see Decisions).
- The address row's "(optional)" labels wrap and push their boxes out of line.
- Country is a bare two-letter box, where Settings has a country select with the country's
  own wording.
- "Send invoices to this email" looks off on a client's only email, though invoices go there
  anyway.
- The Clients list shows one contact per client, and a typo finds nobody (not planned here, see
  Decisions).

Triage: [owner audit triage](../../audits/owner-ux-audit-triage.md) (C-2b, C-3a to C-3c, C-4a,
C-4d).

## User stories

- As an owner taking a call, I want to add a client in as few keystrokes as possible.
- As an owner, I want the client list to show me how to reach someone.

## Acceptance criteria

- [x] A property's address uses the country's wording and order, like Settings → Business
      ("State", "ZIP code" in the US), and its boxes line up at 1280 px. At 360 px they stack.
- [x] Country is chosen from the supported countries, defaulting to the business's.
- [x] Email, phone and street keep the browser's autofill off, so the owner's own details don't
      fill a client.
- [x] On a client's only email, "Send invoices to this email" shows checked and locked, with a
      short note saying why. A second email unlocks it; removing back to one locks it again.
- [x] The Clients list shows the primary email under the phone, at 1280 and 360 px.
- [x] Edit client behaves the same as Add client.
- [x] The list never shows another business's clients (cross-tenant test).

## Out of scope

- Address lookup or geocoding (CLI-01 backlog).
- Typo-forgiving search (see Decisions).
- A separate Archived filter: the tab shows once a client is archived (PLT-19).

## Decisions

- Autofill stays off for email, phone and street. It's deliberate: it stops the owner's own
  details filling a client (owner, 2026-12-19).
- On a client's only email, "Send invoices to this email" shows checked and disabled (locked),
  with a subtle helper note explaining why (owner, 2026-12-19).
- The Contact column shows the primary email under the phone (owner, 2026-12-19).
- Typo-forgiving search: not yet. Substring search stays through launch (owner, 2026-12-19).
