---
id: QTE-01
title: Quote builder
domain: quotes
milestone: M2
depends_on: [CLI-01, CAT-03, CAT-04, PLT-08]
---
# QTE-01 · Quote builder

> Requirements: [05-quotes](../../plans/05-quotes.md) R1–R6

## Summary

The core screen of the product. An owner or admin builds a professional, accurate quote for a
client in under three minutes — on a phone in a driveway or at a desk — picking items from the
catalog, adjusting quantities and prices, and seeing totals update live.

## User stories

- As an owner standing at a client's house, I want to build a quote on my phone in a couple of
  minutes so that I can send it before I leave.
- As an admin, I want to add a one-off custom line item without adding it to the catalog.
- As an owner, I want to offer a discount and see exactly what the client will pay.

## Acceptance criteria

- [x] Owners/Admins create a draft quote for a client (picker or inline create) and optionally a
      property; the quote gets the next sequential number for the business.
- [x] Line items can be added from the catalog (copying name, description, unit, price, taxable)
      or as custom items; quantity, unit price and description are editable; items can be
      reordered and removed.
- [x] Discounts per line and/or on the whole quote, fixed or percentage.
- [x] Taxes apply per CAT-04 (default rates, per-line taxable flag, client exemption, per-quote
      override). Subtotal, discount, tax per rate, and total update live and use the shared
      PLT-08 calculation.
- [x] Quote fields: title, message to client, internal notes (never client-visible), terms
      (defaulted from settings, editable), expiry date (defaulted from settings), attachments
      (photos/PDFs, limited count/size).
- [x] Draft work is never lost on mobile (autosave or equivalent); drafts can be deleted.
- [x] A "preview as client" action is available (consumed by QTE-03 once built).
- [x] The builder is fast and usable at 360 px; adding an item is ≤ 3 taps from the builder.
- [x] Technicians cannot create or view quotes (pending the backlog toggle).
- [x] Tests cover totals math integration, numbering under concurrency, roles and tenancy.

## Out of scope

- Sending (QTE-04), PDF (QTE-02), client page (QTE-03), lifecycle/list (QTE-06).
- Optional/alternative items, templates, deposits (backlog).

## Open questions

- ~~Show per-line totals including or excluding tax?~~ Resolved: excluding; tax is summarized
  per rate below the lines.
- ~~Should a quote be able to cover multiple properties?~~ Resolved: no; one property per quote.

## Decisions

- #495, 2026-12-01: with several properties a new quote (or a quote moved to that client) starts
  on none and asks the owner to choose; it isn't sent until one is chosen (the issue's
  recommendation, accepted by the owner, 2026-12-01). One property is still filled in for them,
  also when the builder opens a draft whose client has since got their first one. Jobs follow the
  same rule (JOB-01; owner, 2026-12-01).
  The line's boxes say what to type: Unit's hint is "e.g. hour" and Price reads "Price per unit".
- #289, 2026-11-22: the quote and invoice builders save one way, as you go. "Save draft" only
  shows if autosave isn't running. Leaving within the app waits for the save, and asks first if
  it can't be saved; failures show in red by the header and by "Changes save as you go", worded
  by cause (errors to fix, signed out, retrying). "Send quote" / "Send invoice" match the send page.
- #493, 2026-12-01: a line may be saved without a name while drafting, but a draft quote or
  invoice isn't sent until each line has one (the send says which lines; the builder marks them).
  A fixed quote discount over the subtotal still comes off only up to it, and the builder says so
  beside the box. A refused save (a negative quantity, say) leaves the totals as last saved.
- #587 (owner, 2026-12-02): a decimal-comma price ("12,50") is refused with "Use a dot for cents,
  like 12.50" ("1,250.00" and "1,250" still read), everywhere money is typed. A quantity that would
  be stored as 0 is refused ("use at least 0.0001"); one rounded to 4 decimals says "Rounded to
  0.6667" under the line. A line price over $1,000,000 or a quantity over 100,000 (quotes,
  invoices, the job form; a service's price over $1,000,000, on its form or Set your prices) asks "Is $X right?" and saves once
  "Yes, that's right" is ticked for those values; the hard limits stay at the columns'. On a
  progress invoice, the quantity box's help says it counts units of each line and points to
  "Bill this much of what's left (%)" (#506). JOB-09's done, logged and picked quantities take a
  line's bounds (refused plainly, never a 500); a done quantity over 100,000 asks in the dialog.
- #590 (2026-12-02): a save refused because another tab saved first shows **Your unsaved text**
  (what this tab typed that the saved quote or invoice doesn't have) to copy, and **Load the
  latest** asks first. The refused send's "Line 1 has no name" toast goes once every line is named,
  and the note by "Changes save as you go" points up instead of repeating "Not saved". An approved
  quote's page says it can't be edited and points to **Change quote** and **Duplicate**; its
  editor URL goes there with the same message.
