---
id: JOB-04
title: Technician day view
domain: jobs
milestone: M3
depends_on: [JOB-02]
---
# JOB-04 · Technician day view

> Requirements: [06-jobs](../../plans/06-jobs.md) R10, R11, R12

## Summary

Technicians need exactly one screen: where am I going today, what do I need to know, and how do
I mark it done. Build a fast, phone-first "My day" that works with gloves on and a weak signal.

## User stories

- As a technician, I want to open the app and see today's visits in order so that I know my day.
- As a technician, I want to tap the address for directions and tap to call the client.
- As a technician, I want to add notes and photos and mark the visit complete on site.
- As an owner, I want to know when work actually started and finished.

## Acceptance criteria

- [x] Technicians land on "My day" after sign-in: today's assigned visits in time order, then
      upcoming days; Owners/Admins can also open their own "My day".
      *Then anything still open from earlier, then the next 14 days.*
- [x] Each visit shows client name, time/window, property address (opens the device's maps app),
      access notes, tap-to-call and tap-to-text, job instructions and line items (names and
      quantities; prices hidden unless the business allows technicians to see prices).
      *The address opens Google Maps directions (the app where installed).*
- [x] Technicians can mark Start and Complete (timestamps recorded), add notes, and attach
      photos from the camera (count/size limited; uploads tolerate poor connections with clear
      progress and retry).
      *Up to 30 photos a visit, 20 MB each, cleaned of their metadata like quote photos. The day view sends them one at a time with progress, and keeps a failed one with Retry.*
- [x] Completing the last visit of a job notifies Owners/Admins that all its visits are done.
      *Whoever completes it (crew or office), or cancels the last open visit after work was done; once until a visit opens again.
      The alert is "All visits done": "All visits on J-0003 are done. Complete the job to bill it.", linking to the job (#496).*
- [x] The job doesn't complete itself: while every visit is done and the job is open, its page shows
      a banner with Complete (JOB-09 confirms what was done there). Visits closed by completing the
      job read "Not needed: job completed", not cancelled, on the job page, the crew's screens
      and the client timeline (#496). *Their cancel events carry `by_job`, so a reason typed by hand
      still reads as cancelled.*
- [x] Technicians can only see visits assigned to them and the client/property info for those
      visits; direct URLs to anything else are denied.
- [x] The view is fast (< 1 s on 4G), large-tap-target friendly, and installable to the home
      screen.
      *My day renders in about 120 ms locally; Add to Home Screen opens the app at /admin, which takes technicians to My day.*
- [x] A business setting controls whether technicians see prices.
      *Settings → Documents → Jobs; off by default. Owners and Admins always see them.*
- [x] Tests cover visibility rules, start/complete, photo upload and tenancy.

## Out of scope

- Offline mode, time tracking, materials, on-site signature, "on my way" texts (backlog; the email is JOB-12).
- Technicians creating quotes or invoices (backlog toggle).

## Open questions

- ~~Photo storage/retention per plan~~ *Decided (#625): visit photos count toward the plan's
  storage, are refused at the cap, and follow the business's retention policy (BIL-07).*
- ~~Should a technician be able to un-complete a visit?~~ *Decided: yes, the same day (business time).*

## Decisions

- #289, 2026-11-22: Home is the one place to start. Office members reach My day from Home ("Your
  day", on today's card) and don't see it in the menu; people who only do field work land on it
  and keep it in the menu, as before. My day itself is unchanged: the phone-first day view.
  Built as is (owner, 2026-11-22).
- #496: the job doesn't complete itself when the crew finishes the last visit; the alert says what
  to do and the job page shows a banner with Complete (owner, 2026-12-01).
- #496: the "ready to invoice" alert is renamed "All visits done", so it doesn't promise what the
  job list doesn't show yet (owner, 2026-12-01). Its stored kind keeps the old name, so members'
  email choices carry over.
