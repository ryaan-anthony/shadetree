# 13 · Mobile app: backend gaps and build order

> **Proposal, 2027-01-01.** Part of [the mobile app plan](13-mobile.md). Rule numbers such as 5.2 are from there.

## Backend gaps

Shadetree has the business rules but no way for an app to reach them: there's no mobile API, no token sign-in and no push. This was checked against the repo at commit 710699a (Dec 31, 2026).

### Needed for field work

| Gap | Today | Needed |
| --- | --- | --- |
| API | Server-rendered pages, and JSON only for the calendar and two pickers | Versioned endpoints for the day, visits, work, notes, photos, requests, catalog and drafts, scoped to one business |
| Sign-in | Browser sessions, with Google sign-in | A token per phone, shown with the person's other sessions and revocable there |
| Sending twice | No shared protection | An action ID stored per business, returning the first result again |
| Changes since | Nothing | "What changed since", including what's no longer theirs |
| Offline times | Only timer starts keep the phone's time. Visits use the server's. | The same for visit start and finish, notes and work |
| Photo labels | None | Before or After, client or team, and a link from the marked copy to the original |
| Past visits | Not shown to technicians | A read-only list for the property, without prices |
| Push | In-app and email only | Phone registration, plus sending through Apple and Google |

### Needed for approvals

| Gap | Today | Needed |
| --- | --- | --- |
| On-site abilities | No switch on the built-in Technician role | Change the job, Collect payment, on every plan |
| Approving on a staff phone | A signed-in staff member who opens the client's link finds the answer buttons off | A short-lived approval for one document, tied to who handed it over |
| Drawn signature | Typed name only | An image, covered by the evidence code and deleted when a client is erased |
| Technician changes | Office only | Draft and present, on their own jobs |

### Needed for payment

| Gap | Today | Needed |
| --- | --- | --- |
| Completing and billing on site | Office only | Allowed on their own job's last visit, by rules 5.2 to 5.4 |
| Tap to Pay | Checkout pages only | A Stripe location and [connection token on the business's own account](https://docs.stripe.com/terminal/features/connect.md?connect-charge-type=direct), and a payment tied to the invoice |
| Recording it | "Card (in person)" means typed in by hand | A separate confirmed in-person card payment, so it can't be edited or entered twice |
| One attempt at a time | Pay page only | One lock across both |

### Needed for the additions

| Gap | Today | Needed |
| --- | --- | --- |
| Workday | Nothing starts or ends a day | A start and end per person per day, with no hours kept |
| Location | None | The latest spot per person, who may see it, and each person's consent |
| Map pins | Addresses are text only | A looked-up spot for each property, and a way to move it. Shared with the scheduler's map. |
| Checklists | In the backlog | Lists on services, answers on visits, and what's needed |
| Alert choices | Email on or off for each kind | Push on or off for each kind, and hiding names on a locked phone |

### Outside the app's code

- **Firewall:** the staging server's outbound allow-list is kept by hand. Apple's and Google's push hosts need adding, and production's rules need checking.
- **Staging:** Cloudflare Access sits in front, so test builds need their own way through.
- **Legal pages:** the data terms describe typed signatures. Drawn ones, push and speech need adding.
- **Stores:** check Apple's and Google's current rules on deleting accounts in the app, and on mentioning plans that are bought on the web.

## Build order

1. **Groundwork:** the shared pricing cases and sync stories, the API, and token sign-in. No app yet.
2. **Field work on one platform:** My day, visits, photos, notes, checklists, offline and alerts. Used by a real crew before the second app starts. Start with whichever phone that crew carries.
3. **The second platform, and the team map:** the same field work, tested against the same stories. Then Start my day, stops on a map and live locations.
4. **Quotes and approvals:** quote drafts, photo markup, client mode, signatures, job changes, the owner's switches.
5. **Getting paid:** on-site bill, pay page QR code, cash and check, then Tap to Pay.

Apply for Apple's Tap to Pay approval during step 2, since step 5 can't ship without it.
