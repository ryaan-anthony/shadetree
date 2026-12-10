---
id: NTF-01
title: Transactional email foundation
domain: notifications
milestone: M2
depends_on: [CAT-02]
---
# NTF-01 · Transactional email foundation

> Requirements: [08-notifications](../../plans/08-notifications.md) R1–R6, R10

## Summary

Quotes, visits and invoices all travel by email, and a lost or spam-foldered email is a lost
job. Build the shared foundation every client-facing email uses: authenticated sending,
business branding, reply-to the business, delivery tracking and bounce handling.

## User stories

- As an owner, I want emails to my clients to come from my business name and replies to reach
  my inbox.
- As an owner, I want to know if an email to a client bounced so that I can fix the address.
- As a developer, I want one way to send a branded client email with tracking.

## Acceptance criteria

- [ ] Client-facing emails send from a platform sending domain with SPF, DKIM and DMARC
      configured, using "<Business name> via Shadetree"-style display names and the business's
      email as reply-to. *In place: sending from `getshadetree.com` over SMTP, the display name
      and reply-to. Still to do: the provider's DNS records (ADR 0017).*
- [x] A shared branded layout (logo, brand color, business contact footer, plain-text part) is
      used by all client-facing emails; it renders well in major clients and dark mode. *The
      logo is an inline image in the email (Content-ID), not a link back to the app, so it
      shows without "load images" and opening an email sends nothing to Shadetree.*
- [x] Every outbound email is recorded per business with type, recipient, related record, time
      and delivery outcome. *Outcome as the SMTP server reports it (sent, refused, failed); later
      bounces and complaints stay in the provider's dashboard (ADR 0017) until NTF-05. An email the server
      refused or that couldn't be sent goes on the client's timeline and tells the team
      (QA #274).*
- [x] Addresses the mail server refuses suppress further sends to that address for that business
      and flag the client record; staff can clear the flag after fixing the address.
- [x] Sending is asynchronous with retries; failures are visible on the related record.
- ~~Staging cannot email real clients (sandbox or allow-list).~~ *Dropped by the owner
      2026-11-20: staging is a controlled environment that only emails known people. The
      optional mail sandbox (`MAIL_SANDBOX=true`, PLT-09, ADR 0025) remains for anyone who wants it.*
- [x] The message catalog in 08-notifications is kept in a single place in the app; previews of
      each message are available in development.
- [x] Platform emails (auth, invitations) use a Shadetree-branded variant of the layout.
- [x] Tests cover layout rendering, reply-to, suppression and SMTP failure handling.

## Out of scope

- Team in-app notifications (NTF-02). SMS, editable templates, per-business sending domains
  (backlog).

## Decisions

- #580 (owner, 2026-12-02): every client email and client page ends with "Sent using Shadetree. Report
  this email" (or page), plan or not. The link opens a small public form (no account, rate-limited)
  whose report reaches the operator console with the business, document and the client's note.
- #617 (owner, 2026-12-09): the trial's two tips emails to Owners (day 1 and mid-trial, BIL-05) are
  product guidance, not transactional, so each carries a one-click "Stop these tips" link (and the
  List-Unsubscribe headers mail apps show) that turns trial tips off for that person, in every
  business; the link opens a page with the button (nothing changes on opening it) and works
  without signing in. Emails about the account, such as the trial-ending reminders, stay on. The
  tips carry Shadetree's postal address (`PLATFORM_POSTAL_ADDRESS`); while it's unset they aren't sent.
- #580: while Shadetree checks a renamed business, its client emails are kept as "Held for a quick
  check" (not the owner's test email) and go out unchanged when an operator releases them.

## Open questions

- ~~Provider choice (cost at free-tier volume, event webhooks) — ADR.~~ Resolved: the product
  owner's provider over plain SMTP, with no provider integration (ADR 0017). In development,
  letter_opener_web opens every email in the browser at `/letter_opener`.
- ~~Sending domain?~~ Resolved: the root domain `getshadetree.com` (G8). Its DNS records are listed
  in ADR 0017.
- ~~Staging sandbox?~~ Resolved: none by default (owner, 2026-11-20); `MAIL_SANDBOX=true` is optional.
- ~~Track opens?~~ Resolved: no (privacy, unreliable); client-link views (PLT-12) are the signal.
