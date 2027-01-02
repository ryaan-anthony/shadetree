# 13 · Mobile app

> **Proposal, 2027-01-01.** Rows marked Decided under [What version 1 includes](#what-version-1-includes)
> are the owner's. Everything else is proposed, and the [open questions](#open-questions) are his
> to answer. No specs or issues exist for it yet.

Version 1 is a phone app for the person at the job. It covers the day from the first alert to the last payment, and field work keeps going with no signal. A technician should manage it on the first morning without training, and a client should feel safe holding the phone. See the [screens](../mockups/tech/mobile-app.html), the [walkthrough](../mockups/tech/mobile-walkthrough.html) and the [screen specifications](13-mobile-screens.md).

## What version 1 includes

| Topic | Version 1 | Status |
| --- | --- | --- |
| Who can sell, change and collect on site | The owner decides per role. Owners and Admins can; Technicians can once it's switched on. | Decided |
| With no signal | Visits, notes, photos, timers, start and finish, work done, checklists and quote drafts. Approvals, sending and payments need signal. | Decided, checklists proposed |
| New features | Tap to pay, drawn signatures, photo markup | Decided |
| Live team map | The owner, and roles they choose, see where the team is | Decided. How sharing starts and stops is proposed. |
| How it's built | A Swift app for iPhone and a Kotlin app for Android, with heavy quality checks | The owner's direction |
| From the Jobber review | Checklists, today's stops on a map, new requests on site, push alerts | Proposed |
| Later | Good/Better/Best quotes. They change quotes, totals and approval on the web too, and [05-quotes D4](05-quotes.md) keeps them in the backlog. | Decided |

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

## Easy to pick up, easy to trust

Every screen is judged against two people: a technician on day one, and a client who has never heard of Shadetree.

### For the technician

- **One next step.** The main button always says what to do next, in the words a crew uses: Start my day, On my way to Rosa, Start visit, Finish visit, Collect.
- **First morning in under two minutes.** Open the invitation, sign in, see today. There's no tour. Alerts, location and camera are each asked for when first needed.
- **Nothing to clean up at night.** Notes, photos, work and time are saved as they happen.
- **Mistakes are cheap.** Undo is always offered, and a finished visit can be reopened the same day.
- **Quiet unless the day changes.** No badges for things they can't act on.

### For the client

- **They know who's coming.** First name, photo and arrival time, on the business's own page.
- **No surprises on price.** They see what they already approved, what's being added and the new total before they sign.
- **It looks like the business, not the software.** The business's name, logo and color lead on every client screen.
- **Their card stays theirs.** The phone's own payment screen reads the card. Nobody types or stores a number.
- **They keep a copy.** Every approval and payment offers one on the spot, and the same record is on their page.
- **No pressure.** No thanks is always as easy to reach as Approve.

## What the market shows

Jobber is the closest competitor. It aims at small crews and covers most of the same day. This comes from its site, help pages and a small sample of store reviews, not from using the app.

| What Jobber does | What we do |
| --- | --- |
| [Checklists](https://help.getjobber.com/hc/en-us/articles/115009740048) with required questions. A missed one warns, and the visit can still be finished. | Add them, attached to a service so nobody has to remember |
| [A map of the day](https://help.getjobber.com/en/topics/jobber-app/) on its home screen | Add today's stops on a map |
| [Works offline](https://help.getjobber.com/en/articles/use-the-jobber-app-offline/) for schedules, timers, new notes, checklists and finishing a visit. A visit shows offline only if the app was opened after it was booked. | Go further: download new visits by themselves, and let people edit notes and draft quotes offline |
| [Pins a location](https://help.getjobber.com/en/articles/gps-waypoint-tracking/) when someone takes an action. Live tracking is a [separate vehicle product](https://getjobber.com/features/gps-tracking/). | Show the team live from the phones they carry |
| New clients and requests can be added in the field | Add a short request form, so a neighbor's "can you do mine?" isn't lost |
| Spanish for technicians, on [selected teams](https://www.getjobber.com/features/field-service-management-app/) | An open question below |

Its [Google Play page](https://play.google.com/store/apps/details?id=com.getjobber.jobber) shows 4.4 stars. Recent reviews there complain of crashes, lost quotes and work that vanished before it was finished. Never losing work is therefore a launch requirement, not a nice extra.

Left out on purpose: location timers, in-app two-way texting, an AI receptionist and car dashboards. Saved cards, optional quote items, expenses and QuickBooks are worth planning next, mostly on the web side.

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

One more ability is for the people running the day: **See the team map**. Owners have it, and can give it to any role. Technicians don't have it by default.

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
| See visits, access notes, past visits | Works for the 14 days My day already covers. New and changed visits download by themselves. |
| On my way | The text still opens. Shadetree records it later, and doesn't email the client if the arrival time has passed. |
| Start, finish, timer, work done, checklists, notes, new requests | Works. Keeps the time of the tap, up to 24 hours back, as timers do today. |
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

* **1.8** Start my day opens the day. It shows the stops on a map and the first visit. End my day closes it, and offers itself when the last visit is finished.
* **1.9** Start and End my day record no hours. Timers still cover client work only ([JOB-11](../specs/jobs/JOB-11-time-tracking.md)).
* **1.10** Map shows today's stops, numbered in order, with the next one highlighted. Addresses that can't be found are listed under it.
* **1.11** The client's visit page shows who is coming, when, and the approved price. It follows the business's team profile setting ([JOB-12](../specs/jobs/JOB-12-on-my-way.md), [ACC-09](../specs/accounts/ACC-09-team-member-profiles.md)).
* **1.12** New request takes a name, a mobile number, an address, a few words and photos. It goes to the office, or becomes a quote if the person can draft one.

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

* **4.7** A checklist belongs to a service and appears on each of its visits. Each item is a tick, a photo or a short answer, such as the product used.
* **4.8** An item can be marked Needed. Finishing with one missing shows it and asks why. It never traps someone at a client's house.
* **4.9** Starter checklists come with each industry, ready to edit or ignore.
* **4.10** Checklists work offline, and keep who ticked what, and when.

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

## Alerts

An alert earns its place only if it changes what someone does next. Most of these already exist in Shadetree as in-app and email notices ([NTF-02](../specs/notifications/NTF-02-team-notifications.md)), so push is a new way to deliver them, not a new system.

### Technicians

| Alert | Says | Buttons |
| --- | --- | --- |
| Morning summary | 4 stops today. First: Hal Jensen at 8:00 AM |  |
| Added to a visit | New visit at 4:30 PM. June Park, site visit |  |
| Visit moved | Tom Okafor moved. Now 2 to 4 PM, was 1:00 PM |  |
| Visit cancelled | Tom Okafor cancelled. June Park at 4:30 is next | Directions to June, Call Tom |
| Instructions changed | Rosa Delgado: keep mulch off the rose bed |  |
| Their quote or change answered | Hal Jensen approved your quote |  |
| Timer or location left on | Still working? Your timer is running | End my day, Keep going |
| Something hasn't sent | 2 photos still waiting. They'll send when you have signal |  |

### Owners and the office

| Alert | Says | Buttons |
| --- | --- | --- |
| New request | Ana Ruiz, 416 Birch Lane. Mulch, front beds | Call Ana, Book a visit |
| Quote or change answered | Rosa approved a change. Stump grinding, +$190.80 |  |
| Paid | Rosa Delgado paid $922.36. By card, with Marcus |  |
| All visits done | The bill is ready to check |  |
| Needs attention | A payment was disputed, or an email didn't arrive |  |

### Rules

- **Say it in the alert.** The first line is the news. Nobody should have to open the app to learn what changed.
- **Nothing private on a locked phone.** Never a gate code, a phone number or a note from the client. Technicians never see amounts they can't see in the app. A setting hides names too.
- **Quiet by default.** Outside business hours, only changes to today or tomorrow make a sound. The rest wait for the morning.
- **Group and replace.** Three changes to one visit are one alert with the latest time.
- **Hold them while a client has the phone.** Alerts are kept back in client mode, and shown after it's unlocked.
- **One event, one alert.** Nobody is told about something they did. If push arrives, the matching email is skipped unless they ask for both.
- **Push can fail.** The Alerts tab is the full record, and My day is always right without it.
- **Ask at the right moment.** The app explains alerts on the first morning, before the phone's own question. Not now is remembered, and it isn't asked again that month.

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
| Push alerts | Changes to the day, answers from clients, payments. See Alerts. | Alerts tab and email |
| Location | The live team map, and "You're at 412 Birch Lane. Start visit?" Only between Start my day and End my day. | Everything else works. The map shows "Not sharing". |
| Maps, phone, messages, share sheet | Directions, calls, written texts, sending a link or PDF | Copy the address, number or link |
| Haptics | Start, finish, approval, payment, error | Nothing lost |

**LiDAR isn't in version 1.** Shadetree has nowhere to put a measurement, and most of the phones in use won't have the sensor.

## Live team map

The owner, and the roles they choose, see where the team is during the workday. This changes JOB-11, which ruled out GPS.

- **Being signed in isn't the switch.** People stay signed in for weeks. Sharing runs only between Start my day and End my day, and stops by itself after business hours with a reminder.
- **The map shows** each person's latest spot, how old it is, and what they're doing: driving, at a visit, no signal, or not sharing.
- **Old spots never look live.** After 5 minutes without an update, the pin turns to an outline with its age.
- **No trail at first.** Only the latest spot is kept, and it's deleted when the day ends. That's enough to send the nearest person, and far less to protect.
- **The technician always knows.** My day says "Sharing location", and the phone shows its own sign. They can stop at any time, and the map says "Not sharing" without an accusation.
- **Consent comes first.** The app says who can see it, when it runs, that it works while the app is closed, and that no record is kept. Each person accepts it themselves, and the date is saved.
- **Battery matters.** Updates slow down when someone is parked. It needs a full workday test on older phones.

**Before launch:** have a lawyer check the notice. Rules on tracking workers differ by state, and [Maine, Connecticut, Delaware and New York](https://www.manatt.com/insights/newsletters/state-law-updates-in-california-maine-and-new-york) require notice. Maine also lets workers decline a tracking app on their own phone, so the app must work fully without it. Google also [reviews background location](https://support.google.com/googleplay/android-developer/answer/9799150) before an app can use it, and Apple reviews the reason given.

### Tap to Pay limits

|  | iPhone | Android |
| --- | --- | --- |
| Device | [XS or later](https://docs.stripe.com/terminal/payments/setup-reader/tap-to-pay?platform=ios) with a passcode. No iPads. | [Android 13 or later](https://docs.stripe.com/terminal/payments/setup-reader/tap-to-pay.md?platform=android) with NFC and a security update from the past 12 months |
| Turning it on | [Only an administrator](https://developer.apple.com/design/human-interface-guidelines/tap-to-pay-on-iphone) should accept Apple's terms, so a technician sees "Ask the owner" | No terms step in Stripe's setup guide |
| Button label | "Tap to Pay on iPhone", required by Apple | "Tap to Pay" |
| Before launch | Apple approves it twice: once to build, once to release. Apply first. | Developer options must be off on the phone |
| PIN entry | Supported | Fails if an accessibility service is running, so offer the pay page |

## Two native apps, one set of rules

Swift and Kotlin give the best camera, offline storage, background sync and payments. The risk is two apps that drift apart, so the rules are tested once and run against both.

- **The server owns the money.** The phone totals only drafts. Clients approve and pay the server's number.
- **Shared pricing cases.** The server makes thousands of random quotes with the right totals. Swift, Kotlin and the browser's `pricing.js` must all match to the cent, or the change can't merge. Today the browser copy is checked on six cases.
- **Shared sync stories.** "Finish offline, office cancels, reconnect" and others like it are written once, with the expected result. Both apps must pass every one.
- **One contract with the server.** Both apps are tested against it, and a change that breaks an older app fails the build.
- **Old versions keep working.** The server supports earlier apps, and can ask for an update when it can't.
- **Real phones, every release.** A new and an old phone of each kind, in airplane mode, in sun, with gloves and with a low battery. Tap to Pay can't be tested any other way.
- **Independent checks.** Expected results come from the server or this plan, never from the agent that wrote the code.
- **Slow rollouts.** Each release goes to one crew, then a few, then everyone, and stops if crashes or stuck items rise.

**A proposed bar for launch:** no saved work is lost in 1,000 simulated drops of signal, 99.8% of sessions don't crash, My day opens in under a second from a cold start, and five technicians who have never seen it finish a visit unaided.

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

## Open questions

1. **Do Start my day and End my day control sharing, with no hours kept?** Recommended: yes. It keeps the November decision that Shadetree isn't a timesheet.
2. **Should the technician app launch in Spanish too?** Recommended: yes. The owner has called the Hispanic market key, and this app has far less text than the whole product. It changes the English-only launch.
3. **Which plans get the team map?** Recommended: Pro and Business. Free has two people, and location has a running cost.
4. **Is it fine for a missing Needed item to warn, not block?** Recommended: yes, like every other warning in Shadetree.
5. **Are the on-site switches free on every plan?** Recommended: yes. A two-person Free business needs them most, and custom roles stay a Pro feature.
6. **Can a technician complete the job in order to bill it?** Recommended: yes, for people who can collect, on the last visit, with nothing unpriced or unapproved. It changes JOB-09's rule that only the office completes jobs.
7. **Is Tap to Pay on every plan?** Recommended: yes, like online payments. Stripe's in-person fees fall on the business's own account.
8. **Is 7 days right before a phone locks its saved data?** A shorter limit protects gate codes better. A longer one suits remote work.
9. **Which phone does the first test crew carry?** That decides which app is built first.

Client replies to texts land in the technician's own messaging app. Google Play [limits reading and sending texts](https://support.google.com/googleplay/android-developer/answer/10208820?hl=en) mostly to default messaging apps, and iPhone doesn't let other apps read them, so Shadetree can't show replies.

## Sources

- Shadetree repo, commit 710699a: plans 00 to 08, specs JOB-04, 06, 09, 11 and 12, QTE-05, 07 and 10, PAY-02 to 07
- Stripe: [Tap to Pay on iPhone](https://docs.stripe.com/terminal/payments/setup-reader/tap-to-pay?platform=ios), [Tap to Pay on Android](https://docs.stripe.com/terminal/payments/setup-reader/tap-to-pay.md?platform=android), [offline payments](https://docs.stripe.com/terminal/features/operate-offline/overview), [Terminal with Connect](https://docs.stripe.com/terminal/features/connect.md?connect-charge-type=direct)
- Apple: [Tap to Pay on iPhone guidelines](https://developer.apple.com/design/human-interface-guidelines/tap-to-pay-on-iphone)
- Google Play: [SMS permissions](https://support.google.com/googleplay/android-developer/answer/10208820?hl=en)

* Jobber: [app page](https://www.getjobber.com/features/field-service-management-app/), [app help topics](https://help.getjobber.com/en/topics/jobber-app/), [offline](https://help.getjobber.com/en/articles/use-the-jobber-app-offline/), [Google Play listing](https://play.google.com/store/apps/details?id=com.getjobber.jobber)
* Location: [Google Play background location](https://support.google.com/googleplay/android-developer/answer/9799150)
