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
      - **Billed**: what the sent invoices charged, after every discount (before deposits);
        **Added during the work** (billed lines not on the quote) and **Extra discount on
        invoices** (staff's own), each when there is some; **Over-billed**: PAY-08's;
      - **Deposits**: paid, applied and left (PAY-07, once it exists);
      - **Still expected**: max(0, approved + added − not going ahead − shortfall − billed − extra).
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
- [x] Recurring quotes show JOB-10's series view instead: Approved is the per-occurrence total
      times the occurrences (per occurrence with no end), skipped ones are Not going ahead, and
      the quote closes when the series ends. *(JOB-10: `SeriesProgress`.)*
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
- Billed matches what the sent invoices charged; staff's own discounts show as "Extra discount on
  invoices" and lines not on the quote as "Added during the work" (owner, 2026-12-02).
- Dropping the last of the work with some of the quote's discount not given: the dialog says how
  much, then it's "Owed to the client" (owner, 2026-12-21, #759). It says what to do: void the
  unpaid invoice and bill again, or refund what's been paid (owner, 2026-12-22; `OwedToClient`).
- If the invoices gave more of the discount than the work done earned, the same dialog says how much
  the business is short. Billing for it is left to them (owner, 2026-12-22).

## Implementation notes

- `quote_line_items.not_going_ahead_quantity`/`_note`; the check: `claimed + it <= quantity`.
- Closed is `quotes.closed_at`; the quote stays `approved`. `Quote#refresh_progress!` keeps it and
  `lines_finished_count` under the quote lock on every job complete/cancel/reopen, mark/undo and
  invoice send or direct-bill void. Quantity-0 lines aren't work. Backfilled.
- One money definition with #506's summary (`QuoteProgress#totals`, ADR 0031): Still expected =
  Left to bill = PAY-08's forward figure (unsent work drafts + the rest priced as one more invoice
  would bill it); total = billed + it. Not going ahead and shortfall are QuoteValue differences;
  "added" balances the rows. Extra: a work invoice's staff discounts against its job or quote line.
- Later: PAY-07 adds deposits to `_progress_totals`, capped by `still_expected_cents`; JOB-10's
  `recurring?` hides this view, refuses marking and stops closing.
