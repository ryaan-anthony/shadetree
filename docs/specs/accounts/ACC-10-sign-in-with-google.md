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
Email and password keep working for everyone; the operator console doesn't change.

## User stories

- As a new owner, I want to start with my Google account so I don't make up another password.
- As an invited technician, I want to accept with one tap on my phone.
- As an existing user, I want Google to just work with the account I already have.

## Acceptance criteria

- [ ] "Continue with Google" on sign-in, sign-up and invitation acceptance. Shadetree asks Google
      for name and email only. Off (no button) unless the Google sign-in settings are present.
- [ ] A new person signing up this way gets an account with Google's name and email, already
      confirmed (no confirmation email or banner), and goes on to create their business (ACC-01).
- [ ] Google must report the email as verified; otherwise sign-in is refused with a plain message
      and nothing is created or linked.
- [ ] Auto-link (owner, 2026-12-09): signing in with Google for an email that already has an
      account links Google to it and signs in. The person gets an email saying Google sign-in
      was added, with how to remove it. If that account was never confirmed, its password and
      sessions are cleared first, so whoever created it can't keep a way in (pre-hijacking).
- [ ] Once linked, the account follows the Google account, not the address: changing the email
      in Shadetree (ACC-06) or in Google doesn't break or move the link.
- [ ] Invitations (ACC-03): accepting with Google works only when the Google email matches the
      invited address (ignoring letter case); otherwise the page says which address the
      invitation is for and nothing is accepted.
- [ ] Account settings show "Google sign-in: on" with Remove, and a "Set a password" option for
      accounts without one. Remove is refused until a password is set, so nobody is locked out.
      Password reset by email also works for a Google-only account (it sets a password).
- [ ] Deleting a Google-only account (ACC-06) confirms by signing in with Google again instead
      of the password.
- [ ] Google sign-ins are sessions like any other: "remember me", the sessions list and "sign
      out everywhere" (R4) apply; a lockout from failed passwords doesn't block Google sign-in.
- [ ] The privacy policy gets a new version and the sub-processors page lists Google (sign-in:
      name and email), through MKT-03's versioning.
- [ ] The button follows Google's branding rules, works at 360 px and with a keyboard, and its
      errors are announced; axe passes on sign-in, sign-up and the invitation page.
- [ ] Tests cover new accounts, auto-linking (confirmed and unconfirmed), unverified emails,
      invitation matching, email changes, Remove and Set a password, deletion, a refused or
      cancelled Google consent, and the button being off without settings.

## Out of scope

- The operator console (password and two-factor stay, OPS-01) and client links (no accounts).
- Other providers (Microsoft, Apple): backlog. Two-factor for owners: backlog.

## Decisions

- Auto-link existing accounts by verified email; invitations need a matching email; Google-only
  accounts can set a password; operators unchanged; legal pages updated (owner, 2026-12-09).

## Open questions

- Is the privacy policy change material (people who accepted it are asked again at their next
  sign-in, MKT-03)? Recommendation: no; Google sign-in is optional and only used by choice.
