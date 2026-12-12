---
id: CLI-04
title: Request inbox
domain: clients
milestone: M2
depends_on: [CLI-03, QTE-01]
---
# CLI-04 · Request inbox

> Requirements: [04-clients](../../plans/04-clients.md) R14, R15, R16

## Summary

All incoming work requests — from the public form or entered by staff after a phone call — land
in one inbox where the team can see what's new, turn a request into a quote in one tap, and
archive what isn't going anywhere.

## User stories

- As an owner, I want to see new requests at a glance so that I respond before competitors do.
- As an admin, I want to log a phone request so that it doesn't live on a sticky note.
- As an owner, I want to create a quote from a request without retyping anything.

## Acceptance criteria

- [x] Requests have statuses New, In progress, Quoted, Archived; status changes automatically to
      Quoted when a quote is created from it, and can be changed manually otherwise.
- [x] The inbox lists requests newest first with client, property, requested services, age and
      status; filters by status; a badge in navigation shows the New count.
      *A request for "As soon as possible" (the form's choice, or "ASAP" typed by staff) has a
      badge in its row and at the top of the request; other timings stay quiet (#497).*
- [x] Opening a request marks who viewed it and shows all submitted details and photos.
- [x] Owners/Admins can create a request manually (client picker/inline create, property,
      services, notes, source such as phone/email/walk-in). *Any catalog service, not only the
      form's.*
- [x] "Create quote" opens the quote builder pre-filled with client, property, requested
      services as line items, and request photos available as attachments; the request links to
      every quote created from it. *A typed address that isn't one of the client's properties is
      shown in the builder for staff to add; nothing is added to the client automatically.
      What they wrote is copied to the quote's internal notes, and from there to a job made
      from the quote (#497).*
- [x] While a quote from the request is still an unsent draft, "Create quote" opens that draft
      instead of making another; once it's been sent, more quotes can be made.
      *A sent quote being revised, or an archived draft, doesn't hold it; a draft whose client
      was changed still does. The notice names who drafted it, if someone else.*
- [ ] With Quotes on, Owners and Admins also have "Create job" next to "Create quote" while the
      request is New or In progress. It makes the job as ACC-11 does with Quotes off (client,
      property, services at today's prices, photos, notes), the request becomes "Job made" and
      links to it. A quoted request offers no "Create job" (its job comes from the quote);
      technicians can't use it while Quotes are on (#655).
- [ ] The request page calls the client "New client" when staff logged it for a client added
      just for it (the "New client" modal), not "Existing client" (#655).
- [x] Requests appear on the client's page.
- [x] A form request that matched an existing client under a different name shows the name typed
      ("Typed as …") in its inbox row, on the client's timeline and on the request (#511). *It's
      compared with the client's current name, so renaming the client can make it appear or go.*
- [x] Internal notes can be added to a request.
- [x] Technicians have no access; tenancy and role tests exist.

## Out of scope

- Assignment of requests to members (CLI-07); lead sources reporting, SLAs (backlog).

## Open questions

- ~~Should "In progress" exist, or is New/Quoted/Archived enough?~~ Keep it, for requests
  needing a site visit before quoting.

## Decisions

- The inbox refuses a second draft quote from a request while one is still open, and opens the
  existing draft; more quotes are allowed once the earlier one has been sent (owner, 2026-11-22).
- A sent quote being revised, or an archived unsent draft, doesn't hold the request (coordinator).
- The request's text goes into the new quote's internal notes, where the client never sees it
  (owner, 2026-12-01).
- No "as soon as possible" visit time on the follow-up form; ASAP shows on the request, the
  list and the new-request alert instead (owner, 2026-12-01).
- #590 (R3-63, 2026-12-02): a request that named no service makes a draft with one blank line
  to fill in, and the notice says so.
- #655 (beta QA, owner's review 2026-12-12): "Create job" with Quotes on reuses ACC-11's path,
  for the office only. A technician "fix it now" flow is M6 (JOB-04 Out of scope).
- #655: a staff-logged request is from a new client when the client was added in the day before
  it and has no earlier request (chosen by Claude).

## Implementation notes

- #289: owners see a request as "Request for Lawn mowing" (or "<client>'s request of <date>" on
  its quote) in lists.
- #591: each request has the business's own number, R-0001, like Q-0001 (a per-business count
  shows a business only its own volume). It heads the request page ("Request R-0001 · …") and
  the request search finds it, so an owner can look up the number a caller gives. Existing
  requests were numbered in each business's order of creation.
- One open draft per request: `ServiceRequest#create_quote!(once: true)` checks under the lock,
  as QTE-07's follow-up path does, and `AlreadyQuoted` redirects to the draft. The inbox can
  still quote an archived request, as before.
