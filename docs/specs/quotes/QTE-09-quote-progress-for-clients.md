---
id: QTE-09
title: Quote progress for clients
domain: quotes
milestone: M6
depends_on: [JOB-09, PAY-06, PAY-08, CLI-05]
---
# QTE-09 · Quote progress for clients

> Requirements: [05-quotes](../../plans/05-quotes.md) R13, R22

## Summary

Transparency is a first principle. Once a quote is approved and split into jobs (JOB-09), the
client's quote page shows where every service stands and what's been billed, so they never have
to ask. Work that won't be done is marked "Not going ahead", with a note the client sees, and
the quote closes once everything is done or not going ahead.

## User stories

- As a client, I want to see which services are booked, done and billed, and what's still to pay.
- As an owner, I want to drop the shed from the quote, tell the client why, and close the quote.

## Acceptance criteria

- [x] On an approved quote's client page each line shows its status, split by quantity where it's
      split: "To do", "Booked for Tue, Dec 3", "Done Tue, Dec 3", "Billed" (only once the invoice
      is sent, linking it) or "Not going ahead" with the note. A job with nothing booked reads "To
      do"; a shortfall "Done: 5 of 6"; a progress-billed line "Billed $X of $Y". No job numbers,
      cancel reasons or internal notes.
- [x] Lines added during the work are listed under "Added during the work", each with what was
      billed for it.
- [x] The totals, each at its value after discounts (PAY-08's shares) with tax, from sent
      invoices only:
      - **Approved**: the latest approved quote, valued on PAY-08's base (completed or billed
        quantity at the price kept, the rest at the current price; QTE-10);
      - **Not going ahead** and **Shortfall**: what's dropped and what was done short, if any;
      - **Billed**: final bills after shares, plus progress not yet credited (before deposits);
      - **Over-billed**: PAY-08's, on its own line when there is some;
      - **Deposits**: paid, applied and left (PAY-07, once it exists);
      - **Still expected**: max(0, approved − not going ahead − shortfall − billed).
      A note says tax is worked out on each invoice, so totals can differ by a few cents.
- [x] Staff can mark a line, or the part of it still to do, "Not going ahead", with an optional
      note the client sees, and undo it while that part isn't in a job. JOB-09's check counts it,
      so it can't be booked, and a job reopening onto it is refused.
- [x] Cancelling a job asks what happens to its work: **Rebook later** (back to "To do", the
      default) or **Not going ahead** (with the optional note).
- [x] The quote stays Approved, showing "2 of 3 done" on the staff list and page, with a
      "Partly done" filter; it becomes **Closed** once every line is done or not going ahead.
      A closed quote still allows Create invoice and deposit take-backs; reopening a completed
      job (JOB-09) takes it back to Approved. Marking, undoing and cancel's choice take the quote
      lock, then the jobs by id, then the lines (JOB-09's order).
- [x] The staff client timeline (CLI-05) records a job made from a quote (which services), a job
      cancelled (what was freed or dropped), work marked not going ahead or undone, and the quote
      closing.
- [ ] Recurring quotes show JOB-10's series view instead: Approved is the per-occurrence total
      times the occurrences (per occurrence with no end), skipped ones are Not going ahead, and
      the quote closes when the series ends.
      *Recurring quotes come with JOB-10, which depends on this spec and adds the series view.*
- [x] Erasing a client (INS-02) scrubs the "Not going ahead" notes with the documents' text.
- [x] The quote PDF (QTE-02) stays as approved; progress is on the page only.
- [x] Owners, Admins and ACC-07 roles with office access mark work not going ahead; technicians
      and quote-only members can't (tested). Another business's quote lines are not found.
- [x] Works at 360 px: line statuses, the totals, and the mark dialog.
- [x] Tests: each line state and split, shortfalls, progress, added lines, each total with and
      without dropped work, Billed only after sending, mark and undo, cancel's two choices,
      closing, recurring, the timeline, erasure, roles, tenancy.

## Out of scope

- Client actions on progress (asking to drop or rebook work; they still call or email).

## Decisions

- Each line shows to do, booked for a date, done, billed, or not going ahead with its note; the
  page shows the approved total, billed so far, deposits and what's still expected
  (owner, 2026-11-22).
- Work that won't be done is marked "Not going ahead" with an optional note the client sees.
  Cancelling a job offers Rebook later or Not going ahead (owner, 2026-11-22).
- The quote stays Approved with "2 of 3 done" and a "Partly done" filter, then becomes Closed
  once every line is done or not going ahead (owner, 2026-11-22).
- Done lines show their date. No email when work is marked not going ahead: staff tell the
  client, and the page shows the note (owner, 2026-11-22).
- The total formulas and "Billed only once sent" (coordinator; follows the owner's model).

## Implementation notes

- `quote_line_items.not_going_ahead_quantity`/`_note`; the check is `claimed + not going ahead <=
  quantity`, so `to_do_quantity` (and PAY-08's `done?`/`nothing_left?`) leave it out.
- Closed is `quotes.closed_at` on a quote that stays `approved` (billing, take-backs and the PDF
  carry on; staff and client see "Closed"). `Quote#refresh_progress!` keeps it and
  `lines_finished_count` under the quote lock on every job complete/cancel/reopen, mark/undo and
  direct bill made/voided/deleted. Partly done: a finished line or a completed job. Backfilled.
- `QuoteProgress`: `rows`, `added`, `totals`, `still_expected_cents`. Finished: nothing to do and
  every live claim a completed job or direct bill. Values: current price less the line's discount
  and its part of the quote's (as the quote spreads it), with tax per rate; Approved uses
  `kept_value_cents`; Billed is sent final bills less their invoice's quote-discount share, with
  its tax, plus uncredited sent progress (a staff discount isn't counted).
- Later: PAY-07 adds deposit rows to `_progress_totals`, capping with `still_expected_cents`;
  JOB-10's `recurring?` hides this view, refuses marking and stops closing. Seeds: "Garden makeover".
