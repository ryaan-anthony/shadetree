---
id: ACC-01
title: Sign up & sign in
domain: accounts
milestone: M1
depends_on: [PLT-05, PLT-07]
---
# ACC-01 · Sign up & sign in

> Requirements: [02-accounts](../../plans/02-accounts.md) R1, R2, R4

## Summary

Basic sign-up, confirmation, sign-in and password reset already exist. Bring them up to the new
UI foundation and product principles: minimal friction to get started, safe defaults, and
clear states for unconfirmed accounts.

## User stories

- As a prospective owner, I want to sign up with just my name, email and password so that I can
  try Shadetree immediately.
- As a returning user, I want to sign in quickly and stay signed in on my phone.
- As a user who forgot my password, I want to reset it from my email.

## Acceptance criteria

- [ ] Sign-up asks only for name, email and password (with strength guidance) and acceptance of
      the terms; it then lands the user in business creation (ACC-02). *First and last name stop
      at 100 characters in the form itself, so nothing is lost to a round trip (#487).*
- [ ] A confirmation email is sent; unconfirmed users can sign in and set up, but see a
      persistent "confirm your email" banner with resend, and cannot send anything to clients
      until confirmed (enforced where sending happens).
- [ ] Sign-in supports "remember me"; repeated failures trigger a temporary lockout with an
      unlock path; sign-in, password reset and resending the confirmation don't reveal whether
      an email has an account. Sign-up does (owner, 2026-12-01, #510), and so do the invitation
      page and changing your email: accepted trade-offs, reasons in the security review checklist.
- [ ] Password reset and change work end-to-end with expiring tokens.
- [ ] "Sign out of all devices" invalidates other sessions.
- [ ] All auth screens use the public layout, work at 360 px, and meet accessibility standards.
- [ ] Auth emails use the platform email layout (pre-NTF-01 a plain branded layout is fine).
- [ ] Existing auth tests are updated; new tests cover the unconfirmed-user restrictions.
- [x] Sign-up says, under the email field, that a link will be emailed to confirm it and is
      needed before anything goes to clients or teammates (#516). A mail domain a keystroke or
      two from a common one (gmail.com, yahoo.com, hotmail.com, outlook.com, icloud.com, aol.com,
      comcast.net and a few more) gets "Did you mean …?" before the account is made, which can
      be taken ("Use it") or turned down ("keep mine"; pressing "Create account" again also keeps
      it) (#485).
- [x] A short password says how many characters it needs: "Password needs at least 10
      characters", and the strength meter counts down ("4 more to go") (#485).
- [x] The banner says nothing goes to clients or teammates yet (no quotes, invoices, team
      invitations or automations),
      shows the address the link went to, and has "Wrong address? Change it" to the account
      page's email field (#485, #516). Where a send needs a confirmed email (the quote and invoice
      send pages, the Team page's invitation form, automations), the reason is shown above and
      the button is disabled, so nothing typed is lost (#516).
- [x] Confirming an email while someone else is signed in on that browser names the confirmed
      address, says who is still signed in, and offers "Sign out"; confirming as yourself is
      unchanged (#512). Confirming signed out signs nobody in: it opens sign-in with the email
      filled in and "Your email is confirmed. Sign in to continue."

## Out of scope

- Magic-link sign-in (backlog); Sign in with Google is ACC-10. Operator 2FA (OPS-01). Account deletion (ACC-06).

## Decisions

- **Fixing a mistyped address** (owner, 2026-12-01, #485): a "Wrong address? Change it" link on
  the banner, and a "Did you mean …?" check at sign-up for common mail domains.
- **A confirmation link never signs anyone in** (owner, 2026-12-01): it confirms the address
  and opens sign-in (email filled in), so opening the link alone doesn't get anyone in. Signed in
  as that person already: unchanged. Someone else signed in: the #512 notice.
- **Password reset to a never-confirmed address stays as is** (owner, 2026-12-01); the banner's
  "Wrong address? Change it" is the owner's fix.
- **Lockout says so without revealing accounts** (#647, 2026-12-12): a locked account's sign-in
  says "Too many attempts. We've emailed you a link to unlock it"; an address with no account
  says the same after as many failures (10), for as long as a lock lasts (1 hour). After a reset,
  "Save password and sign in" lands in the app (Home, or business setup), never a marketing page;
  asking for a reset shows "Check your email" on the page. Sign-in and reset have "Show password".

## Implementation notes

- An address that was never confirmed is replaced straight away when changed on the account page
  (`User#restart_confirmation`, #485): the new address gets a fresh link, the link sent to the old
  one stops working, and the old address can no longer sign in or reset the password, so a
  stranger's inbox can't take the account. Nothing is sent to the old address. A confirmed
  address is reconfirmed as before (ACC-06).
- The "Did you mean …?" check fuzzy-matches only domains of 8 or more characters (gmial.com,
  yaho.com); short providers (aol.com, me.com, cox.net) are suggested only for a typo in the
  ending (aol.cm), as short names are often real businesses (box.net, gmc.com).
- An invitation typed before confirming isn't kept (#516, the issue's recommendation A): the
  form's button is disabled with the reason above it, as on the quote send page.

## Open questions

- ~~Confirm that unconfirmed users may sign in?~~ Resolved: yes. They can set up but can't send
  to clients until confirmed (`ConfirmedSender`).
- ~~Should sign-up capture the business name on the same screen?~~ Resolved: no. Sign-up stays
  identical for invitees (ACC-03), and business creation is the very next screen (ACC-02).
