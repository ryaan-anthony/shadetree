---
id: ACC-06
title: Account settings & deletion
domain: accounts
milestone: M5
depends_on: [ACC-01]
---
# ACC-06 · Account settings & deletion

> Requirements: [02-accounts](../../plans/02-accounts.md) R3

## Summary

A person manages their own identity — name, email, password, sessions — independent of any
business, and can delete their account in line with privacy expectations, without orphaning a
business that others depend on.

## User stories

- As a user, I want to update my name, email and password in one place.
- As a user, I want to delete my account and know what happens to my data.

## Acceptance criteria

- [x] A personal settings page (reachable from the user menu in every business) edits name,
      email (re-confirmation required before it takes effect, once the address has been
      confirmed) and password (current password required).
- [x] Notification preferences for team emails (NTF-02) are linked from here once available.
- [x] Users can see active sessions (device/browser, last active) and sign out of others.
- [x] Account deletion requires password re-entry and explains consequences.
- [x] Deletion is blocked while the user is the sole Owner of any business that has other
      members or data; the user is told how to transfer ownership or delete the business first.
- [x] On deletion, memberships end, the user's personal data is removed or anonymized, and
      historic records show a neutral "former member" label.
- [x] Email change and deletion send confirmation emails to the relevant addresses. An address
      that was never confirmed (often a typo at sign-up) is replaced straight away and the new
      one gets the link (ACC-01, #485).
- [x] Tests cover the sole-owner rule and anonymization.

## Out of scope

- Deleting a business (owner action) — covered by OPS-04 at launch; self-serve backlog.
- Two-factor authentication for business users (backlog).

## Decisions

- **Business deletion stays operator-assisted at launch** (owner accepted the recommendation, M5
  planning); account deletion is self-serve (owner's request).
- **Signing out one browser ends remember-me for that browser only** (#403). A
  `remembered_session` cookie beside Devise's names the session it may resume; it resumes only
  while that session is active. Sign out, "sign out everywhere" and a new password still end
  remember-me everywhere. Remember-me cookies from before this need one sign-in.
- **A signed-in browser with no session record is signed out**, including everyone signed in
  before this shipped (one sign-in each): otherwise a copied pre-launch cookie could never be
  signed out from the list.

## Implementation notes

Part 1 (settings page, sessions):
- The account page (Devise's edit registration, now in the plain app layout) already edited
  name, email (reconfirmed) and password (current password needed); it's linked from the user
  menu in every business. It now links team email choices (NTF-02) and lists where you're signed
  in.
- `UserSession` (config/initializers/user_sessions.rb): each sign-in starts one; the browser
  keeps "id:secret" in its session (only a digest is stored) and a permanent `browser_id`
  cookie, so signing in again in the same browser replaces its old session. Each request checks
  it's active and notes activity at most every 5 minutes; signing out ends it. Listed (this
  browser first): active in the last 30 days, as "Chrome on Mac · last active … · IP · signed in
  …"; sessions quiet for 90 days are deleted when that person next signs in.
- Signing out another browser (`Users::BrowserSessionsController`) ends it on its next request
  ("signed out from another device"); "Sign out of all other browsers", a new password and a
  password reset end every other session too (and any session Devise turns away is ended in
  the list). Public pages (`public_page!`: client links, the request form, marketing, Devise's
  email links and sign-up, invitations) sign an ended browser out quietly and still show
  (#317, #378); the account page keeps the note.

Part 2 (deletion):
- "Delete your account" on the account page lists what happens, needs the password, and confirms.
  `User#delete_account!` keeps the row (so quotes, visits and notes still point somewhere) but
  removes the name, email (becomes `deleted-user-<id>@deleted.invalid`), password, tokens,
  sessions and notifications; ends every membership; takes them off open visits; and replaces
  their name or email where it was written into other records (crew names in visit history,
  teammates' notifications about them, invitations they accepted, test emails they sent
  themselves). A business only they owned with nothing in it is closed, with its contact
  details, logo and pending invitations removed, and its Stripe subscription cancelled (BIL-04). A deleted account can't sign in and shows as
  "Former member"; invitations they sent name the business instead; the team page says "deleted
  their account" and won't reactivate it or change its role.
- It locks the businesses they own first (as role changes do), so two Owners deleting at once,
  or one deleting while the other is demoted, can't leave a business without an Owner. Rate
  limited (5 tries in 10 minutes).
- Blocked while they're the only active Owner of a business with other active members or any
  clients, requests, quotes, jobs or invoices; the page names the business and says to make
  another member an Owner (Team page) or contact Shadetree to close it.
- `AccountMailer#deleted` goes to the address the account had. Email changes already sent a
  confirmation to the new address and a notice to the old one (Devise); now tested.
