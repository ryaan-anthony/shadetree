---
id: CAT-07
title: Locations
domain: catalog
milestone: M5
depends_on: [CAT-06, JOB-03, BIL-01]
---
# CAT-07 · Locations

> Requirements: [03-catalog](../../plans/03-catalog.md) R16, R17

## Summary

Some businesses run more than one base (two branches, a north and a south yard). Let a business add
locations, each with its own address, contact details, time zone, hours and team, and filter work
by location, while single-location businesses never see any of it.

## User stories

- As an owner with two branches, I want each branch's quotes and calendar kept apart so that
  each manager sees their own work.
- As a client, I want my quote to show the branch I'm dealing with, with its phone number.
- As a solo operator, I don't want to see anything about locations.

## Acceptance criteria

- [x] Every business has a primary location, created automatically from its profile. Location
      settings stay hidden until a second location is added.
- [x] Owners/Admins can add, edit and archive locations: name, address, phone, email, time
      zone, business hours and closures (the CAT-06 settings, per location).
- [x] Members can be assigned to one or more locations; a member's default location sets the
      default for documents they create.
- [x] Requests, quotes, jobs and invoices belong to a location. The request form can be
      per-location or ask the client to choose.
- [x] Client-facing pages, PDFs and emails show that location's contact details (#514: its address too).
- [x] Lists, the calendar and the dashboard can be filtered by location. The filter is
      remembered per member.
- [x] Scheduling warnings and reminders use the location's hours and time zone.
- [x] Document numbering stays sequential per business (an optional per-location prefix is
      allowed). *Unchanged; no per-location prefix was added.*
- [x] Multiple locations are a plan feature (BIL-01). On downgrade, existing locations stay readable but no new ones can be added; beyond one, they become inactive (#622).
- [x] Tests cover the hidden single-location experience, per-location hours and time zones,
      filtering and tenancy.

## Out of scope

- Per-location prices and taxes (CAT-08) and payment accounts; limiting members to their location.

## Decisions

- **Visibility filters only** (recommendation accepted): no location permissions; ACC-07 unchanged.
- **One payment account per business** for now (the current model); see the open question.
- The client page shows the street address, the same lines as the PDF (owner, 2026-12-01, #514).
  A document already at an archived location says "(archived)" in its Location field and badge.
- The main location's address, contact details, time zone, hours and closures stay on the
  business profile (Settings → Business and Hours), so single-location businesses see no change.
- A member's filter starts where their new documents do (their default, else the one location
  they work at). Visits keep their location's time zone: the all-locations calendar lays out on
  the business's clock, names a visit's zone when it differs, and converts drops to the visit's
  clock. Moving a job to a location in another zone keeps its visits' clock times.
- A location's time zone left as "same as the business" follows later changes to it.
- A location's or the business's time zone change keeps the clock times of visits and request
  follow-ups booked on that clock, on the same date (owner, 2026-12-01); a location with its own
  zone isn't affected by the business's.
- Moving a job, or changing a time zone, moves only open visits (and follow-ups not yet done);
  completed and cancelled visits keep the moment they happened (owner, 2026-12-01).
- NTF-04's deferred "location" condition is added to automations.
- Downgrades (#622, owner, 2026-12-09): on a one-location plan the owner's choice (default main) stays active; the others are **inactive**, not archived: booked work (jobs, visits, invoices, payments) carries on, nothing new starts there, records stay; the business works as one-location (no filter or choice, request links land at the active one); members' defaults move. The owner can swap which one is active; the active one can't be archived while others are inactive. Upgrading restores them.
- Scope after QA (owner, 2026-12-01, #515): clients keep no location (they can be served by
  several); the data export stays one file with a Location column on document tables; only
  accepted members can be placed at a location (an invitation carrying one waits for owners to
  ask); the Team page shows each person's locations, read-only; branding and numbering stay
  business-wide.

## Implementation notes

- `Location` (`primary`, address, phone, email, timezone, weekly_hours, archived_at) and
  `LocationMember`; `business_users.default_location_id` and `location_filter`. `Business#primary_location`,
  `#multiple_locations?` (archived count), `BusinessUser#document_location`. Plan feature `locations`.
- `ClockTimes.keep` re-reads booked times in one UPDATE per table, for a job move and for a
  business's or location's zone change; what the client was told is re-read too, so a job move no
  longer leaves the client "not up to date" and its day-before reminder held back.
- `OpeningHours.new(location)`; closures without a location are the main location's. Settings →
  Locations (`Admin::LocationsController`); the Hours tab takes `?location=`.
- `AtLocation` on `ServiceRequest`, `Quote`, `Job`, `Invoice`: from the source document, else the
  member's default, else main. `#contact` (location or business) feeds the client layout, contact
  block, PDF letterhead and email footer and reply-to. Request links take `?location=<uid>`.
- `LocationFilter` (`filters_by_location Model, only:`) scopes lists, the schedule (its grid in
  that location's zone) and the dashboard; a PATCH saves it, `?location=` in a GET doesn't (#590). `Visit#place`, `VisitWarnings` and `VisitReminders`
  use the job's location. `MarketingHelper::COMING_SOON` no longer lists locations.
- Location badges on lists and documents, a location on calendar cards and the visit panel, and
  Location columns plus a locations table in the data export (INS-02). Dev seeds: the feature
  comped for the demo business, a "North yard" location (Priya) with a request.
- Team page (#515), once there's a second location: read-only "Works at" (ticked active locations,
  else active default, else "no location yet") beside the role, full-width on phones.

## Open questions

- One payment account per business, or payouts per branch? **(blocking for franchise-style
  customers)** Built with one per business for now.
