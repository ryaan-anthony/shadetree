---
id: ACC-03
title: Team invitations & membership
domain: accounts
milestone: M1
depends_on: [ACC-02]
---
# ACC-03 · Team invitations & membership

> Requirements: [02-accounts](../../plans/02-accounts.md) R8, R9

## Summary

Owners and Admins bring their team into Shadetree by email invitation, choosing a role up
front. They can see who has access, resend or revoke pending invites, and deactivate people who
leave — without losing the history of what those people did.

## User stories

- As an owner, I want to invite my technician by email so that they can see their visits on
  their phone.
- As an invitee, I want to accept with one click and set a password if I'm new.
- As an admin, I want to remove access immediately when someone leaves the company.

## Acceptance criteria

- [ ] Team page lists active members (name, email, role, last active), pending invitations, and
      deactivated members.
- [ ] Owners/Admins invite by email with a role (Admins cannot invite Owners). Inviting an
      existing member or pending email is prevented with a clear message. Until the inviter's
      email is confirmed (ACC-01), the reason is shown above the form and "Send invitation" is
      disabled (#516).
- [ ] The invitation email names the business and inviter and links to accept; invitations
      expire (e.g. 7 days) and can be resent (new expiry) or revoked.
- [ ] Accepting while signed out lets a new user create an account (email pre-filled, confirmed
      by the act of accepting) or an existing user sign in; the membership is created and the
      business becomes current.
- [ ] Accepting with a different signed-in account than the invited email is handled clearly.
- [ ] Deactivating a member ends their access to that business immediately (including open
      sessions' next request); reactivating restores it with the same role.
- [ ] Deactivated members still appear by name on historic records.
- [ ] Role and tenancy rules are covered by tests.

## Decisions

- One email per invitation every few minutes (5), counted from the last send: pressing Resend
  sooner sends nothing and says it was sent a moment ago, with Copy link as the other way. The
  limit of 30 invitations or resends per hour per person stays (owner, 2026-12-01, #510).
- The 5-minute resend wait is fine as built (owner, 2026-12-01, #553).
- Deactivating someone on open visits asks, each time, whether to give them to another member
  or leave them unassigned (a visit nobody else is on shows under "Not assigned" with a correct
  count); finished visits and work keep their name; the person now on a visit is notified, the
  one leaving isn't (owner, 2026-12-02, #583).
- A deactivated person who signs in sees "Your access to <business> has ended", never business
  setup, which is only for people who have never been on a team; the switcher lists only
  businesses they can use (#583).
- Accepting an invitation or reactivating someone is checked against the plan's team size under
  the business's lock: "<Business> has no free seats on its plan. Ask the owner." (#579).

## Out of scope

- What each role can do (ACC-04). Member limits per plan (BIL-01/03).

## Open questions

- ~~Should invitations also be shareable as a link?~~ Resolved: yes. "Copy link" on the team
  page, with the same expiry and revocation as the email.
