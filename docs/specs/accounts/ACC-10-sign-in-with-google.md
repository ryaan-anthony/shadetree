---
id: ACC-10
title: Sign in with Google
domain: accounts
milestone: M6
depends_on: [ACC-01, ACC-03, ACC-06, MKT-03]
---
# ACC-10 · Sign in with Google

> Requirements: [02-accounts](../../plans/02-accounts.md) R17

## Summary

People can sign up, sign in and accept a team invitation with their Google account instead of a
password. Most small service businesses already run on a Google address, so this saves a
password and, because Google vouches for the address, the email confirmation step (#516).
Email and password keep working for everyone; the operator console still needs the password.

## User stories

- As a new owner, I want to start with my Google account so I don't make up another password.
- As an invited technician, I want to accept with one tap on my phone.
- As an existing user, I want Google to just work with the account I already have.

## Acceptance criteria

- [x] "Continue with Google" on sign-in, sign-up and invitation acceptance; Shadetree asks Google
      for name and email only. No button unless the Google sign-in settings are present.
- [x] Someone new (from either page) gets an account with Google's name and email, already
      confirmed, after accepting the terms and privacy policy as on sign-up (the versions are
      recorded, ACC-01 and MKT-03); then they create their business.
- [x] Google must report the email as verified, or sign-in is refused and nothing is created.
- [x] Auto-link (owner, 2026-12-09), where Google is the authority for the address: a Gmail
      address, or a work Google account on that address's own domain. Signing in with Google for
      such an address that already has an account links Google to it and signs in; the person is
      emailed that Google sign-in was added and how to remove it. For any other address, Google's
      "verified" can be stale (the mailbox may have changed hands), so the page asks for the
      account's password, or offers an emailed link, once before linking.
- [x] Linking to a never-confirmed account first clears its password and sessions (so whoever
      created it keeps no way in) and confirms it; anything already set up in it stays.
- [x] Only the account's confirmed email is matched (not a pending change), exactly, ignoring
      letter case only (dots and "+" are different addresses). One Google account per Shadetree
      account and the other way round. Once linked, the account follows the Google account:
      changing the email in Shadetree (ACC-06) or in Google doesn't break or move the link.
- [x] Invitations (ACC-03): Google acceptance works only when its email matches the invited
      address, as the password route already requires; otherwise the page says which address the
      invitation is for.
- [x] Account settings show "Google sign-in: on" with Remove, and "Set a password" for accounts
      without one. Remove is refused until a password is set. Password reset by email works for
      a Google-only account (it sets a password). Set a password, changing the email, Remove and
      deletion need a recent sign-in (Google again for Google-only accounts).
- [x] Deleting an account (ACC-06) removes its Google link, so that Google account can't sign
      back in to it.
- [x] If the Google account is deleted or the domain leaves Google, the person signs in with
      their password or sets one by reset; the link just stops working.
- [x] Google sign-ins are sessions like any other: "remember me", the sessions list and "sign out
      everywhere" (R4) apply. A lockout from failed passwords doesn't block Google sign-in.
- [x] The operator console still needs the password and the second-factor code (OPS-01): a Google
      sign-in doesn't open it, and an operator is asked for their password before the code.
- [x] A new privacy policy version and a sub-processors line (Google: sign-in, name and email),
      through MKT-03's versioning. ACC-01's out-of-scope line is updated.
- [x] The button follows Google's branding rules, works at 360 px and with a keyboard, and its
      errors are announced; axe passes on sign-in, sign-up and the invitation page.
- [x] Tests cover new accounts and terms, auto-link and password-first linking, unverified and
      unconfirmed accounts, exact matching, invitations, Remove and Set a password, recent
      sign-in, deletion, the operator console, a cancelled consent, and no settings.

## Implementation notes

- `GoogleSignIn` (on with `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET`; runbook) and Devise's
  OmniAuth, POST-only with forgery protection. The account keeps Google's `sub` (`google_uid`)
  and whether it has its own password (`password_set`). `Users::OmniauthCallbacksController`
  routes sign-in, linking and "confirm it's you"; `GoogleSignUpsController` finishes a new
  account; `GoogleLinksController` asks for the password or an emailed link (30 minutes, same
  browser, tied to the Google account and the password); `RecentSignIn` (10 minutes) guards the
  account page's changes; the operator code page asks for the password after a Google sign-in.
- Privacy policy and sub-processors 2026-12-09, not material (see Open questions).

## Out of scope

- Client links (no accounts). Operators keep the password and code (OPS-01, above).
- Other providers (Microsoft, Apple): backlog. Two-factor for owners: backlog.

## Decisions

- Auto-link existing accounts by verified email; invitations need a matching email; Google-only
  accounts can set a password; operators unchanged; legal pages updated (owner, 2026-12-09).
- Auto-link only where Google is the authority for the address (Gmail, or a work account on the
  address's domain), otherwise password or emailed link first (review of #613: a stale
  "verified" would let a mailbox's former owner in).

## Open questions

- Is the privacy policy change material (people who accepted it are asked again at their next
  sign-in, MKT-03)? Recommendation: no; Google sign-in is optional and only used by choice.
