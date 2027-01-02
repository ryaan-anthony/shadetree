# 13 · Mobile app

> **Proposal, 2027-01-01.** The choices under [What version 1 includes](#what-version-1-includes)
> are the owner's. Everything else is proposed, and the [open questions](#open-questions) are his
> to answer. No specs or issues exist for it yet. Screens: [the mobile app mockup](../mockups/tech/mobile-app.html).

Version 1 is a phone app for the person at the job. It covers the visit from "On my way" to paid, and field work keeps going with no signal. It builds on what Shadetree already does; the office keeps using the web app. The screens are in the [mockup](../mockups/tech/mobile-app.html).

## What version 1 includes

| Decision | Version 1 |
| --- | --- |
| Who can sell, change and collect on site | The owner decides per role. Owners and Admins can; Technicians can once it's switched on. |
| How it's built | Left open. This spec describes behavior, plus the few limits any approach must meet. |
| With no signal | Visits, notes, photos, timers, start and finish, work done, and quote drafts. Approvals, sending and payments need signal. |
| New features | Tap to pay, drawn signatures, photo markup |
| Later | Good/Better/Best quotes. They change quotes, totals and approval on the web too, and [05-quotes D4](05-quotes.md) keeps them in the backlog. |

Three existing rules carry over:

- **Clients never need an account.** They act on a phone handed to them, or through their secure link.
- **Texts open in the technician's own messaging app**, already written, and the technician presses send. Replies stay in that app.
- **The app is in English** at launch, with all text ready to translate.

## The technician in the field

The technician has one free hand, dirty gloves, sun on the screen and a client watching. This map comes from the brief and Shadetree's specs, not interviews. Check it with two or three working crews before building.

|  | At the job |
| --- | --- |
| Does | Checks the phone between tasks, mostly with one thumb. Takes photos to cover themselves. |
| Thinks | "What's the gate code?" "Did that save?" "I don't want to do this again tonight." |
| Feels | Rushed on arrival, awkward when money comes up, exposed when the work grows |
| Hears | "While you're here, could you also…" |

### What gets in the way, and what the app does

| Friction | What the app does |
| --- | --- |
| Gloves, sun, one hand | One main button per screen, 60 high, at the bottom. Nothing tappable under 48. Body text is 16 or larger, with 7:1 contrast. |
| Spotty signal | Every tap is saved on the phone first. One word shows the state: Saved, Waiting or Needs a look. |
| "Could you also…" | **Change the job** takes a photo, a service and a reason, then goes to the client. Extra work isn't billed until they approve. |
| Handing over the phone | The client sees one branded screen with only their document. The technician unlocks the phone to get back. |
| Asking for money | The phone shows the amount, so the technician doesn't have to say it. The client picks how to pay. |
| "Did that card go through?" | If signal drops after a tap, the app blocks a second charge until the first one is settled. |
| Typing notes | A microphone on every note. The words land as text that can be edited. |
| The office moves a visit while the phone is offline | Notes, photos and time are kept. The app says what changed. |
| The battery dies mid-job | Everything up to the last tap is still there on restart, signatures aside. |

## Navigation

A short tab bar holds the places. One button at the bottom of each screen holds the next step. Tabs follow what a person is allowed to do, never their job title.

| Who | Tabs | Opens on |
| --- | --- | --- |
| Field only (Technician) | My day, Alerts, More | My day |
| Office access (Owner, Admin) | Home, Schedule, Work, Alerts, More | Home, with today's visits at the top |

This keeps the web app's rule that Home is where office members start. Work holds requests, quotes, jobs, invoices and clients. More holds the profile, business switcher, items waiting to send, and settings.

### Rules

- **My day leads with the next visit.** Finished visits shrink to one line above it.
- **A visit is one scroll, not tabs inside tabs.** The tab bar hides once a visit is open, so the next step sits under the thumb: Start visit, Finish visit, Collect.
- **Quick choices are bottom sheets.** Anything with typing is a full screen.
- **Nothing important sits in the top corners.** They hold only Back, Close, Undo and status.
- **An alert opens the thing it's about,** and Back goes to My day.

```mermaid
flowchart TB
  subgraph Technician
    A["1. Arrive<br>On my way, gate code, Start visit"] --> B["2. Look and quote<br>Photos, markup, quote draft"]
    B --> C["3. Change the job<br>Added work, photo, reason"]
    C --> D["4. Do the work<br>Work done, before and after, notes"]
    D --> E["5. Get paid<br>Check the bill, collect"]
  end
  A --> F["Client knows when to expect them<br>Text, email and visit page"]
  B --> G["Client approves the quote<br>Needs signal"]
  C --> H["Client signs for the change<br>Needs signal"]
  E --> I["Client pays and gets a receipt<br>Needs signal"]
```

## Who can do what on site

Technicians keep today's limits until the owner turns something on. Each ability covers only the visits and requests they're assigned to.

| Ability | Technician default | Today |
| --- | --- | --- |
| Draft quotes for their requests | On | Exists (`quote_requests`) |
| Send their own quotes | Off | Exists (`send_own_quotes`) |
| Change the job, for the client to approve | Off | New. QTE-10 gives change orders to the office only and leaves technicians to a later spec. |
| Collect payment | Off | New. Invoices, payments and completing a job need office access. |
| See prices on every visit | Off | Exists (a business setting) |

- **Each ability shows only the prices it needs.** Someone who can change a job sees the catalog, the approved total and the new total. Someone who can collect sees that bill. Neither opens other invoices.
- **The server checks every ability, every time.** If one is removed while the phone is offline, the action is refused on sync and kept as a note for the office.
- **Switches belong on the built-in Technician role.** Custom roles start at Pro, and the built-in roles are fixed in code, so a Free business has nowhere to turn these on today.

## Working with no signal

Every field action saves to the phone first, then sends itself. Anything that commits a client or moves money needs signal.

```mermaid
flowchart LR
  W["Waiting<br>Saved on this phone"] --> S["Sending<br>In order, oldest first"]
  S --> V["Saved<br>The office can see it"]
  S -->|signal lost| W
  S -->|something changed| N["Needs a look<br>The server said no"]
  N -->|the person settles it| V
```

| Action | With no signal |
| --- | --- |
| See visits, access notes, past visits | Works for the 14 days My day already covers, once they've been downloaded |
| On my way | The text still opens. Shadetree records it later, and doesn't email the client if the arrival time has passed. |
| Start, finish, timer, work done, notes | Works. Keeps the time of the tap, up to 24 hours back, as timers do today. |
| Photos and markup | Works. Photos stay on the phone until the server confirms each one. |
| Draft a quote, or prepare a job change | Works from the saved service list. Totals are checked again when they arrive. |
| Send a quote, get an approval | Blocked, with the draft kept |
| Issue a bill, take any payment | Blocked. Cash in hand can be written as a note for the office. |

### Rules

1. Each action carries its own ID made on the phone, so sending it twice never records it twice.
2. Actions send in order within a visit. Photos send separately, so a slow upload never holds up "finished".
3. Work done is sent as "my total on this visit", and the server logs the difference. Two technicians never overwrite each other.
4. The office wins on schedule and assignment. The technician's notes, photos and time are always kept.
5. If prices or tax changed since the draft, the app shows both totals before anyone can send it.
6. A phone that hasn't reached Shadetree for 7 days locks its saved data until it does.
7. Signing out, or losing access to the business, removes that business's data. If items are still waiting, the app says so first.

### What the office may have changed meanwhile

| The office… | On sync |
| --- | --- |
| Moved the visit | Shows the new time. Start is accepted after "Start anyway?", as on the web today. |
| Cancelled it | Start and finish are refused. Notes and photos attach to the visit. |
| Gave it to someone else | Notes and photos attach. The technician no longer sees the visit. |
| Completed the job | Work totals are refused and sent to the office as a note, because a completed job's work is locked. |
| Filled the storage plan | Photos stay on the phone, and the owner is told |

## Requirements by stage

Each stage lists its stories, what must be true to call it done, and how it behaves in each connection state. Specs linked in brackets already exist and still apply.

### Stage 1: Job triage and arrival

- As a technician, I want the next stop, the address and the way in without opening anything.
- As a technician, I want to tell the client I'm coming in two taps.
- As an owner, I want to know when work really started.

**Done when**

- **1.1** My day shows the next visit first, with time, client, address, job and access notes. Visits and request follow-ups share one list ([JOB-04](../specs/jobs/JOB-04-technician-day.md), [JOB-06](../specs/jobs/JOB-06-requests-on-my-day.md)).
- **1.2** Directions opens the phone's maps app. Call and Text open the phone's own apps.
- **1.3** On my way offers 15, 30, 45, 60 or a picked time, rounded to 5 minutes. It warns outside the arrival window ([JOB-12](../specs/jobs/JOB-12-on-my-way.md)).
- **1.4** Choosing a time updates the visit page, sends the email where there's an address, and opens a written text. It follows JOB-12's limits of one send a minute and five a day.
- **1.5** With no mobile number on file, Text is replaced by Call. With no email, only the text is offered.
- **1.6** Past visits shows the property's last visits: date, work, notes and photos. It never shows prices or other clients.
- **1.7** Start visit also starts the person's timer unless they turn that off ([JOB-11](../specs/jobs/JOB-11-time-tracking.md)).

| State | Behavior |
| --- | --- |
| Online | Changes from the office appear within a minute, or at once by alert |
| Offline | The saved day stays usable. Directions still opens maps. |
| Syncing | Pull to refresh. The list never jumps under a finger. |
| Error | "Couldn't update. Showing 9:42 AM." with Try again |

### Stage 2: Discovery and quoting

- As a technician, I want to quote what I'm looking at before I leave.
- As an owner, I want to check a new tech's prices before the client sees them.

**Done when**

- **2.1** A quote starts from a request assigned to the person ([QTE-07](../specs/quotes/QTE-07-technician-quotes.md)). It fills in the client, property and tax.
- **2.2** Services come from the saved catalog, with recent ones first. A custom line needs a name and price.
- **2.3** Quantities use a large stepper and a number pad. Line prices and totals follow QTE-01.
- **2.4** Photos can be marked up with an arrow, circle, freehand line or text. Both the original and the marked copy are kept, and both count toward storage.
- **2.5** Each photo is either for the client or for the team only. Team only is the default.
- **2.6** Someone who can send their own quotes sees Show client and Send. Everyone else sees Ready for review.
- **2.7** Sending needs a confirmed email, and follows the new-business send caps and wording checks.

| State | Behavior |
| --- | --- |
| Online | The server confirms totals as lines change |
| Offline | The phone works out totals, and Ready for review waits its turn |
| Syncing | The draft stays open and editable |
| Error | If prices changed, both totals show. If the request was given to someone else, the draft goes to the office. |

### Stage 3: Customer approval and scope changes

- As a client, I want to see what I'm agreeing to and what it costs, without an account.
- As a technician, I want a clear yes before I do extra work.
- As an owner, I want proof of who agreed, to what, and when.

**Done when**

- **3.1** Hand over opens a client screen with the business's brand, one document and nothing else. Back gestures, alerts and tabs are off.
- **3.2** Leaving client mode needs the phone's face, fingerprint or passcode. Reopening the app lands back on the client screen.
- **3.3** Approval takes a full name, a drawn signature and a ticked agreement. The name starts filled in with the client's and can be changed, for a spouse or tenant.
- **3.4** Someone who can't draw can approve with the typed name alone, which stays enough on its own ([05-quotes D1](05-quotes.md)).
- **3.5** The record keeps QTE-05's evidence, plus the signature image, "in person", and who handed over the phone.
- **3.6** Any added line, or a raised quantity or price, needs approval. Pure reductions apply at once, and the client is told ([QTE-10](../specs/quotes/QTE-10-change-orders.md)).
- **3.7** The change screen shows the approved total, this change with tax, and the new total. Only one change can wait for an answer at a time.
- **3.8** Work that isn't approved is never billed. Logging it early shows "Not approved yet" beside it.
- **3.9** Good/Better/Best isn't offered.

| State | Behavior |
| --- | --- |
| Online | The approval is recorded before the thank-you screen appears |
| Offline | Hand over is replaced by "Can approve once you have signal" |
| Syncing | The button reads "Saving…" and can't be pressed twice |
| Error | If signal drops, the signature stays on screen for another try. It's never stored on the phone or sent later. |

### Stage 4: Execution and proof of work

- As a technician, I want to check things off as I go and talk instead of type.
- As an owner, I want before and after photos when a client questions the work.

**Done when**

- **4.1** Tapping a line marks its full quantity done. Holding it opens the number. Hourly lines fill from the timer ([JOB-09](../specs/jobs/JOB-09-jobs-as-parts-of-a-quote.md), [JOB-11](../specs/jobs/JOB-11-time-tracking.md)).
- **4.2** Photos are labeled Before, After or neither, and can be relabeled.
- **4.3** The camera stays open for several shots. After can show a faint Before over the view, to match the angle.
- **4.4** The microphone turns speech into text in the note. No recording is kept.
- **4.5** Finish visit lists anything undone or unapproved, and never blocks on it. An owner can require at least one After photo.
- **4.6** A visit can be reopened the same day ([JOB-04](../specs/jobs/JOB-04-technician-day.md)).

| State | Behavior |
| --- | --- |
| Online | Work and notes show on the job page straight away |
| Offline | Everything works |
| Syncing | Each photo shows its own progress |
| Error | A failed photo keeps a Retry. At 30 photos or a full plan, the camera says so before the next shot. |

### Stage 5: Invoicing and on-site collection

- As a technician, I want the right amount on the screen without doing math.
- As a client, I want to pay the way I like and get a receipt now.
- As an owner, I want to be paid before the truck leaves.

**Done when**

- **5.1** The bill offers itself when the job's last visit is finished and the person can collect. Otherwise, the office gets "All visits done", as today.
- **5.2** The bill completes the job and makes the invoice by the existing rules: done quantities, tax, quote discount, and paid deposits taken off automatically ([PAY-06](../specs/payments/PAY-06-billing-completed-work.md), [PAY-07](../specs/payments/PAY-07-deposits.md), [PAY-08](../specs/payments/PAY-08-progress-billing-discount-shares.md)).
- **5.3** It goes to the office instead if a line has no price, a change isn't approved, or more was done than agreed.
- **5.4** Adding a discount needs office access.
- **5.5** Collect offers Tap to Pay, Pay on their phone (a QR code or link to the client page), and Cash, check or other ([PAY-04](../specs/payments/PAY-04-online-payment.md), [PAY-05](../specs/payments/PAY-05-recorded-payments.md)).
- **5.6** Bank payment (ACH) happens on the client page, when the business has it on in Stripe. It can take days to clear, so the bill reads "Payment on its way", not Paid.
- **5.7** Collecting issues the invoice first, so the payment always has something to land on.
- **5.8** Only one payment attempt can be live per invoice, across Tap to Pay and the pay page.
- **5.9** The client picks an email receipt, a text receipt or none. With no choice after two minutes, a card receipt goes to the email on file, if there is one.
- **5.10** A new payment needs the final amount first, and part payment is chosen before the tap. Refunds stay in Stripe's dashboard.

| State | Behavior |
| --- | --- |
| Online | Paid appears once Stripe confirms, never from the tap alone |
| Offline | Collect is off. Tap to Pay on Android has no offline mode, and iPhone's is a [private preview](https://docs.stripe.com/terminal/features/operate-offline/overview). |
| Syncing | "Checking the payment. Don't charge again." All other ways to pay are off. |
| Error | A decline says nothing was charged and offers every other way to pay |

## Phone features

Permissions are asked for at the moment they're first needed, and every one has a way to carry on without it.

| Feature | Use | If it's off or missing |
| --- | --- | --- |
| Camera and photo library | Visit, quote and change photos. Converts HEIC to JPEG, because the server takes JPEG, PNG and WebP. | Choose existing photos |
| Microphone and speech | Dictated notes, turned into text on the phone where it can be | Keyboard |
| Encrypted local database | The saved day, drafts and waiting items. Gate codes and client details live here. | Required |
| Keychain or Keystore | Sign-in token and database key | Required |
| Face, fingerprint or passcode | Leaving client mode | Shadetree password |
| NFC | Tap to Pay | Pay page, cash, check |
| Push alerts | Visit assigned, moved or cancelled, quote or change answered, payment received | Alerts tab and email |
| Location | "You're at 412 Birch Lane. Start visit?" Off until the person turns it on. Checked on the phone, never sent to Shadetree. | Start by hand |
| Maps, phone, messages, share sheet | Directions, calls, written texts, sending a link or PDF | Copy the address, number or link |
| Haptics | Start, finish, approval, payment, error | Nothing lost |

**LiDAR isn't in version 1.** Shadetree has nowhere to put a measurement, and most of the phones in use won't have the sensor.

**Location isn't tracking.** JOB-11 rules out GPS, so the arrival prompt keeps no history and owners can't see where anyone is.

### Tap to Pay limits

|  | iPhone | Android |
| --- | --- | --- |
| Device | [XS or later](https://docs.stripe.com/terminal/payments/setup-reader/tap-to-pay?platform=ios) with a passcode. No iPads. | [Android 13 or later](https://docs.stripe.com/terminal/payments/setup-reader/tap-to-pay.md?platform=android) with NFC and a security update from the past 12 months |
| Turning it on | [Only an administrator](https://developer.apple.com/design/human-interface-guidelines/tap-to-pay-on-iphone) should accept Apple's terms, so a technician sees "Ask the owner" | No terms step in Stripe's setup guide |
| Button label | "Tap to Pay on iPhone", required by Apple | "Tap to Pay" |
| Before launch | Apple approves it twice: once to build, once to release. Apply first. | Developer options must be off on the phone |
| PIN entry | Supported | Fails if an accessibility service is running, so offer the pay page |

### Limits on the technology choice

- It needs native camera, secure storage, background upload and biometrics.
- Stripe offers Tap to Pay for iOS, Android and React Native. Anything else needs its own bridge to those.
- A web page in an app wrapper can't meet the offline rules for the five stages. It's fine for office screens under Work and More.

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

### Outside the app's code

- **Firewall:** the staging server's outbound allow-list is kept by hand. Apple's and Google's push hosts need adding, and production's rules need checking.
- **Staging:** Cloudflare Access sits in front, so test builds need their own way through.
- **Legal pages:** the data terms describe typed signatures. Drawn ones, push and speech need adding.
- **Stores:** check Apple's and Google's current rules on deleting accounts in the app, and on mentioning plans that are bought on the web.

## Build order

1. **Field work:** API, token sign-in, offline, My day, visits, photos, notes, push. Useful by itself, with no money rules touched.
2. **Quotes and approvals:** quote drafts, photo markup, client mode, signatures, job changes, the owner's switches.
3. **Getting paid:** on-site bill, pay page QR code, cash and check, then Tap to Pay.

Apply for Apple's Tap to Pay approval during step 1, since step 3 can't ship without it.

## Screen specifications

The 21 screens in the [mockup](../mockups/tech/mobile-app.html) show the layouts; the main path can be tapped through. They follow one job: Rosa Delgado's yard, a stump found on site, and $922.36 collected.

### Shared rules

| Part | Rule |
| --- | --- |
| Layout | Title at the top, content scrolls, one main button fixed at the bottom |
| Size | Main button 60 high. Other controls at least 48, with 8 between them. |
| Type | Public Sans. Body 16 to 18, client totals 24 or more. Everything grows with the phone's text size, and buttons stack when they run out of room. |
| Color | Shadetree green for the technician, the business's brand for the client. Status always has a word, never color alone. |
| Motion | Short, and off when the phone asks for less motion |
| Screen readers | Every control is labeled. Amounts are read as money. |

### Arrive and look

**1. My day.** Finished visits as one line, then the next visit, then the rest, with the main button above the tabs.

- The main button follows the next visit: On my way, Start visit, Back to Rosa.
- Tapping Saved opens Waiting to send.
- Empty: "Nothing booked today", with the next visits below. Loading: the saved day, never a blank screen.
- Haptic: none. Nothing has been committed yet.

**2. On my way.** A sheet with four time buttons, Pick a time, the written text and Text Rosa.

- Changing the time rewrites the message. A light tick marks each choice.
- Outside the arrival window, a warning appears above the button and doesn't block it.
- Coming back from Messages shows "On the way, about 10:25 AM" with Change time.
- iPhone reports whether the text was sent. Android doesn't, so Shadetree records only that it was opened.

**3. Arrive.** Address and contact buttons, the way in, what to do, past visits, Start visit.

- No access notes: the card is hidden, not empty.
- Starting gives a firm haptic, and the button becomes Finish visit.
- Another day's visit asks "Start anyway?" first.

**4. Mark up a photo.** The photo fills the screen, with four tools below.

- A mark can be dragged or deleted until the photo is saved.
- Close asks before throwing away marks.
- Red with a white edge, so it shows on grass and brick alike.

**5. Quote with no signal.** Lines, Add service, Photo, a note, the total, Ready for review.

- Swiping a line removes it, with Undo. Edit offers the same without swiping.
- Empty: recent services as large buttons.

### Change the job, get a yes

**6. Change the job.** The added work with its photo, a reason, and three totals.

- No service fits: a custom line with a name and a price.
- While another change waits: "Waiting for Rosa's answer" replaces the button.

**7. Hand over the phone.** One instruction and one button. This pause lets the technician check the total before the client sees it.

**8. Client approves.** Business name, the work, totals, name, signature, agreement, Approve.

- Approve turns on once all three are filled. Tapping it early points to what's missing.
- The signature box holds still while drawing, so the page can't scroll away.
- No thanks asks for an optional reason.
- Clear sits apart from Approve.

**9. Hand it back.** Thanks the client and names the technician. "We emailed you a copy" shows only if it was sent; otherwise, the client can have the link texted.

- Success haptic, strong enough to feel as the phone changes hands.

### Do the work, get paid

**10. Do the work.** Running timer, work lines, before and after, a note with a large microphone, Finish visit.

- Checking a line gives a light tick. Unchecking needs no confirmation.
- While listening, the microphone fills and the words appear live.

**11. Check the bill.** Work, discount, tax, deposit and what's left to pay.

- Fully covered by the deposit: "Nothing to pay", and the button becomes Send receipt.
- Add a discount shows only for office access.

**12. Collect.** The amount and the ways to pay, turned toward the client.

- Tap to Pay opens the phone's own payment screen. Shadetree can't redesign it.
- Payments not set up: Tap to Pay and Pay on their phone are hidden, and the owner sees "Set up card payments".

**13. Paid.** Amount, card and time, then receipt choices. Success haptic and, unless muted, a sound.

### When things go wrong

- **Waiting to send** lists each item by client. A refused item says what happened and has one button to settle it.
- **Approval with no signal** keeps the change and points back to work already agreed.
- **Card declined** leads with "Nothing was charged" and leaves every other way to pay open.
- **Nothing booked today** shows what's coming.

### iPhone and Android differences

| Part | iPhone | Android |
| --- | --- | --- |
| Top of screen | Large title that shrinks on scroll, chevron Back | Top app bar, arrow Back |
| Going back | Swipe from the left edge | System back gesture, with its preview |
| Tabs | Tab bar, tinted icon | Navigation bar, pill behind the icon |
| Sheets | Cancel at the top, drag to close | Drag handle, Back closes it |
| Buttons | 14 corner radius | Fully rounded |
| Time and date | Wheel or compact picker | Material clock and calendar |
| Confirming | Action sheet from the bottom | Dialog in the middle |
| Undo | Banner above the button | Snackbar above the button |
| Permissions | One chance to ask, then only in Settings, so explain first | Can be asked again once. Camera and location offer "Only this time". |
| Alerts | Time-sensitive for visits moved today | One channel each for visits, approvals and payments |
| Client mode | The app can't lock the whole phone, so it covers itself | The same, with optional screen pinning |

## Open questions

1. **Are the on-site switches free on every plan?** Recommended: yes. A two-person Free business needs them most, and custom roles stay a Pro feature.
2. **Can a technician complete the job in order to bill it?** Recommended: yes, for people who can collect, on the last visit, with nothing unpriced or unapproved. It changes JOB-09's rule that only the office completes jobs.
3. **Is Tap to Pay on every plan?** Recommended: yes, like online payments. Stripe's in-person fees fall on the business's own account.
4. **Should owners be able to require an After photo?** Recommended: yes, off by default.
5. **Is 7 days right before a phone locks its saved data?** A shorter limit protects gate codes better. A longer one suits remote work.
6. **Do technicians get the client's reply?** It lands in their own messaging app. Google Play [limits reading and sending texts](https://support.google.com/googleplay/android-developer/answer/10208820?hl=en) mostly to default messaging apps, and iPhone doesn't let other apps read them, so Shadetree can't show replies.

## Sources

- Shadetree repo, commit 710699a: plans 00 to 08, specs JOB-04, 06, 09, 11 and 12, QTE-05, 07 and 10, PAY-02 to 07
- Stripe: [Tap to Pay on iPhone](https://docs.stripe.com/terminal/payments/setup-reader/tap-to-pay?platform=ios), [Tap to Pay on Android](https://docs.stripe.com/terminal/payments/setup-reader/tap-to-pay.md?platform=android), [offline payments](https://docs.stripe.com/terminal/features/operate-offline/overview), [Terminal with Connect](https://docs.stripe.com/terminal/features/connect.md?connect-charge-type=direct)
- Apple: [Tap to Pay on iPhone guidelines](https://developer.apple.com/design/human-interface-guidelines/tap-to-pay-on-iphone)
- Google Play: [SMS permissions](https://support.google.com/googleplay/android-developer/answer/10208820?hl=en)
