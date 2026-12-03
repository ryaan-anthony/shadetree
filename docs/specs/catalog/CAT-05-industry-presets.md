---
id: CAT-05
title: Industry presets
domain: catalog
milestone: M1
depends_on: [CAT-03]
---
# CAT-05 · Industry presets

> Requirements: [03-catalog](../../plans/03-catalog.md) R13, R14

## Summary

"Industry-specific presets, not one-size-fits-all" is a core differentiator. When a business
picks its industry, offer a starter set of services and sensible defaults so the catalog isn't
empty and the first quote can be built immediately.

## User stories

- As a new house-cleaning business, I want common services (standard clean, deep clean,
  move-out clean) added for me so that I just fill in my prices.
- As the operator, I want to add or improve presets without a code deploy.

## Acceptance criteria

- [x] Industries are maintained as data, each with: display name, starter catalog items (name,
      description, unit, taxable, estimated duration; price optional), and default visit
      duration. (Preset content is database rows operators edit without a deploy; the list of
      industries and their display names stays in `config/industries.yml`, because business
      settings validate against it, so adding an industry is a deploy.)
- [x] Presets exist for the launch industry list (see open question) plus a generic "Other".
      *#487 (QA): "Cleaning" became "House cleaning" (same key) beside "Office & commercial
      cleaning", and carpet cleaning, window washing, junk removal and appliance repair were
      added, each with starter services; `db:prepare` loads the new presets on deploy.*
- [x] From the catalog page, an Owner/Admin can preview and add a preset's items in one action,
      choosing which to include. (Onboarding offers the same step: ACC-05.)
- [x] Adding a preset twice does not create duplicates (matching by name is acceptable).
- [x] Items added from presets are ordinary catalog items afterward (fully editable).
- [x] Industry data is seeded in every environment and can be updated by operators
      (a console/command is enough until the operator console exists).
- [x] Tests cover adding, de-duplication and tenancy.
- [x] Right after starter services are added (from the catalog or the setup checklist), the owner
      sees one "Set your prices" page with a price box per unpriced service and saves once;
      blank boxes stay "Price on quote" with no error (#483).

## Out of scope

- Industry-specific request form questions (backlog). Industry marketing pages (backlog).

## Open questions

- ~~Which industries launch with presets, and who writes the starter items?~~ Resolved: every
  industry in `config/industries.yml` has a preset, including the recommended six (pressure
  washing was added as an industry) and "Something else". The first drafts are in
  `db/seeds/industry_presets.yml`; the operator owns the content from here.
- ~~Include suggested prices?~~ Resolved: no. Owners fill in their own prices.

## Decisions

- **Bulk pricing** (owner, 2026-12-01, #483): a "Set your prices" page right after adding starter
  services, one price box per row; a blank box stays "Price on quote". Editing prices in the
  Services list rows can follow later.
- **No CSV import for services** for now (owner, 2026-12-01, #483); the prices page covers the
  common case of a few dozen services.
- **More trades** (owner, 2026-12-01, #487): approved as drafted: "Cleaning" shows as "House
  cleaning" (same key), beside Office & commercial cleaning, Carpet cleaning, Window washing, Junk
  removal and Appliance repair, with the starter services in `db/seeds/industry_presets.yml`.
- **QA round 3 trades** (#589, 2026-12-02): Remodeling & renovation, Tree care, Chimney sweep &
  repair, Gutters, Tile & flooring and Moving join the list, each with starter services in
  `db/seeds/industry_presets.yml` (added to existing databases by `presets:sync` on deploy).

## Implementation notes

- #289: placeholders across the app use the industry's first starter service ("e.g. General pest
  treatment"), or "Service call" without an industry, so no business sees another trade's copy.
- #495: landscaping's "Hedge and shrub trimming" is priced per visit (60 minutes), not per hour.
  Existing databases pick it up with `bin/rails presets:sync OVERWRITE=1` or an operator edit.
  A custom unit shows as "something else" in the unit lists ("e.g. yard, bag").
- #483: `Admin::CatalogPricesController` (`/admin/catalog/prices`) lists the active services with
  no price; services that already have one aren't shown, so saving never changes a set price.
  Both ways of adding starters lead there (the checklist's one-click add carries `from=setup`
  and returns Home on save or skip). Services & prices shows **Set your prices** while any
  service is unpriced.
