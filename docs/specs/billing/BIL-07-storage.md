---
id: BIL-07
title: Storage caps, retention and the Storage page
domain: billing
milestone: M5
depends_on: [BIL-01, BIL-03]
---
# BIL-07 · Storage caps, retention and the Storage page

> Requirements: [09-billing](../../plans/09-billing.md) R15, R16

## Summary

Each plan includes space for photos and attachments (Free 1 GB, Pro 50 GB, Business 150 GB).
Use is counted, uploads stop at the cap, and every business chooses how long photos and
attachments are kept. Settings → Storage shows where they stand and frees space (#625).

## User stories

- As an owner, I want to see how much space we use and when we'll run out, so it never surprises me.
- As an owner, I want old photos to go on their own after a while, but never an invoice.

## Acceptance criteria

- [x] What counts: job, visit and request photos (the request form's too), files on quotes, jobs
      and invoices, and team profile photos, with their resized copies; a file counts once however
      many records hold it. Generated PDFs, logos (and their copies on sent documents), client
      imports, data exports and support ticket files never count.
- [x] Use is kept current when a file is added or deleted, and counted again daily. Operators
      can override the limit per business, as other limits.
- [x] At the cap, every upload path refuses new files server side (quote, job and invoice files,
      visit and request photos, profile photos); staff see why, with links to free space, export
      or upgrade (for those allowed; others: "Storage is full. Ask an Owner to free up space.").
      Uploads straight to storage are refused. Uploads at the same moment take turns, so together
      they can't pass the cap. The request form hides its photos field while full and still takes
      requests; photos that would go over are left out, the client is told which, and the
      request's history says so.
- [x] Retention policy on every plan, from 30 days to 3 years (3 years by default): a daily run
      deletes photos and attachments older than it. Never quotes, invoices, payments, clients or
      jobs, never team profile photos, and never files on open work (drafts and unanswered quotes,
      open jobs and visits, unpaid invoices, open requests) until it closes. A file held by
      several records (a request photo on its quote and job) goes only when all of them can lose
      it, from all at once; only the space that really leaves is counted, shown and logged.
- [x] A shorter policy first shows how many files and how much space it would delete and asks
      to confirm; its first deletion is on the business's day a week later, and Owners are emailed. Choosing the current
      policy again cancels it; a longer one applies at once.
- [x] Settings → Storage (Plan and data, Owners and Admins): a bar of use against the plan, a
      plain-language trend ("At your pace over the last 3 months, you'll reach 1 GB in about 5
      months" or "You're well within your space"), the policy, "Export your data", and "Clean up
      the oldest 10%" (the oldest tenth by size, same rules, team photos kept) with a confirm
      page saying how many files and how much space, that it can't be undone, and offering the
      export first; it deletes exactly the files shown (one on open work since stays).
- [x] Every deletion is logged ("Deleted 214 files older than 1 year, 2.3 GB"), shown on the
      Storage page and the operator's business page. Deleted files follow ADR 0033 (stored copy
      purged 30 days later).
- [x] From 80% the sidebar meter (BIL-06) shows storage; Storage shows use, and Settings → Plan
      warns on a smaller plan's card that new uploads would stop (nothing is deleted, BIL-03, #622).
- [x] Operators see each business's use in the directory (sortable) and its page, and support
      files' total with how long they're kept (30 days to 3 years, 1 year by default); a daily
      run deletes older ones and logs every run in the audit log.
- [x] Tests: counting, every upload path at the cap, the request form, retention skipping open
      work, cleanup choosing the oldest, the confirms, roles, and tenancy.

## Out of scope

- Buying extra storage, and per-file size limits beyond today's.
- Deleting quotes, invoices or other records by age.

## Decisions

- Owner (2026-12-09, #625): the caps, what counts, the retention range and default, the page.
- Claude's defaults (#625): open work is skipped; a shorter policy waits 7 days with an Owner
  email; logos are exempt; support files kept 1 year by default; a file over the remaining space
  is refused even when the business isn't full; profile photos are kept by the retention policy
  as by the clean-up; a file's age is its newest holding's. The trend says how full first ("nearly
  full" from 80%), then net pace (after retention); under 14 days old it's too early to tell.
