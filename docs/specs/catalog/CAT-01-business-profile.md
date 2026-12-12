---
id: CAT-01
title: Business profile
domain: catalog
milestone: M1
depends_on: [ACC-02, PLT-08]
---
# CAT-01 · Business profile

> Requirements: [03-catalog](../../plans/03-catalog.md) R1, R2, R3

## Summary

Capture the business details that appear on every quote, invoice and client email, and the
settings (time zone, currency, document defaults) that other features rely on. Replaces the
current multi-tab setup screen with one clear settings area.

## User stories

- As an owner, I want my business name, contact details and address on every document so that
  clients know who they're dealing with.
- As an owner, I want to set my time zone and currency once so that everything else is right.
- As an admin, I want to set default quote terms and expiry so that I don't type them each time.

## Acceptance criteria

- [ ] Settings → Business lets Owners/Admins edit: name, industry, description, email, phone,
      website, structured address (street, unit, city, region, postal code, country), time zone
      and currency.
- [x] Time zone defaults from the browser at creation; currency defaults from country; both
      validated against supported lists.
- [ ] Document defaults: quote expiry (days), default quote terms, default invoice payment terms
      and invoice terms, and document number prefixes. (Consumers: QTE-01, PAY-01.)
- [ ] Changes take effect for new documents only; existing documents keep the details they were
      created with.
- [ ] Industry options come from data (shared with CAT-05), not a hard-coded list.
- [ ] Technicians cannot access business settings.
- [ ] Validation errors are clear; the page works on mobile.
- [ ] Tests cover validation, role access and cross-tenant denial.

## Out of scope

- Logo and colors (CAT-02). Hours (CAT-06). Multi-location (backlog).

## Open questions

- ~~Snapshot or current details?~~ Resolved: documents copy `Business#document_snapshot`, and a
  sent document never changes (QTE-01 and INV-01 store it).
- ~~Is "country" needed at launch?~~ Resolved: yes, with ten supported countries, each setting
  the default currency and address wording.

## Decisions

- #580 (owner, 2026-12-02): a business name or request-page handle can't include a payment, bank or
  platform brand (PayPal, Stripe, Venmo, Cash App, Zelle, Square, Apple Pay, Google Pay, Chase, Bank
  of America, Wells Fargo, Citi, Capital One, American Express, Visa, Mastercard, IRS, Shadetree),
  matched despite case, spacing, punctuation and look-alike characters; names saved earlier are
  checked again only when changed. The list is kept in the code. After review (owner, 2026-12-02):
  distinctive brands match anywhere in the letters; ordinary words (Square, Chase, Stripe, Visa,
  Citi) only beside or run together with a money word ("Chase Bank", "VisaPay"), so "Chase Lawn
  Care" passes; Shadetree only as the word "shadetree", so "Shade Tree Lawn" passes.
- #673 (owner, D3, 2026-12-12): the list also has tech-support and phone/cable brands (Microsoft,
  Apple, Amazon, Google, Geek Squad, Best Buy, Norton, McAfee, Comcast/Xfinity, AT&T, Verizon,
  T-Mobile, Spectrum). Those that are also surnames or ordinary words (Apple, Amazon, Norton,
  McAfee, Spectrum) match only beside a money word or in a name that says "support" or "help desk",
  so "Apple Valley Plumbing" and "Norton Electric" pass; AT&T and T-Mobile only as words. The
  business email (and a location's) can't be a Shadetree address, a listed brand's own domain or an
  address that passes for a brand; free mailboxes (Gmail, Outlook, iCloud, AT&T, Comcast…) are
  fine. The business and location phone is checked like a client's (7 to 15 digits). Each is
  checked when it changes. A test keeps a list of real trade names that must pass.
- #289, 2026-11-22: Settings has one entry point (/admin/settings, the first page the member can
  open) and four groups: Business (details, hours, locations, branding, request form), Money
  (quotes, jobs & invoices; taxes; card payments), Messages (emails to clients, automations) and
  Plan and data. Each page keeps its URL and its permission; the groups live in SettingsHelper.
- #493, 2026-12-01: a number prefix is saved without trailing dashes ("ABC-Q-" becomes "ABC-Q"),
  since numbers add their own; numbers already given out are never changed.
- #646, 2026-12-12: the "Name your business" step shows the time zone picker (US zones first) with
  the browser's zone picked; a browser that reports UTC picks nothing. A business with no zone, or
  UTC, gets a Home banner for those who can change settings ("Your times show in UTC. Set your time
  zone"), and every "Times in UTC" carries the same link (others are told the owner can set it).
