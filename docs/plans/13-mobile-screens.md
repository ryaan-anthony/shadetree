# 13 · Mobile app: screen specifications

> **Proposal, 2027-01-01.** Part of [the mobile app plan](13-mobile.md).

The 33 screens in the [mockup](../mockups/tech/mobile-app.html) show the layouts; the main path can be tapped through. A [76-second walkthrough](../mockups/tech/mobile-walkthrough.html) plays the same story. They follow one job: Rosa Delgado's yard, a stump found on site, and $922.36 collected.

## Shared rules

| Part | Rule |
| --- | --- |
| Layout | Title at the top, content scrolls, one main button fixed at the bottom |
| Size | Main button 60 high. Other controls at least 48, with 8 between them. |
| Type | Public Sans. Body 16 to 18, client totals 24 or more. Everything grows with the phone's text size, and buttons stack when they run out of room. |
| Color | Shadetree green for the technician, the business's brand for the client. Status always has a word, never color alone. |
| Motion | Short, and off when the phone asks for less motion |
| Screen readers | Every control is labeled. Amounts are read as money. |

## Start the day

**Morning.** The stops on a small map, the first visit, the location switch, Start my day.

- On later days the switch remembers the last choice.
- Starting late or forgetting changes nothing else. On my way and Start visit open the day too.

**Today on a map.** Numbered stops, the next one highlighted, and a sheet with its address and Directions.

- Finished stops turn gray. Tapping a pin moves the sheet to that visit.
- No signal: saved pins on a plain background, and the list still works.

**Asking for alerts and location.** One question per screen, in plain words, with Not now just as easy to reach. The phone's own question comes after.

## Arrive and look

**My day.** Finished visits as one line, then the next visit, then the rest, with the main button above the tabs.

- The main button follows the next visit: On my way, Start visit, Back to Rosa.
- Tapping Saved opens Waiting to send.
- Empty: "Nothing booked today", with the next visits below. Loading: the saved day, never a blank screen.
- Haptic: none. Nothing has been committed yet.

**On my way.** A sheet with four time buttons, Pick a time, the written text and Text Rosa.

- Changing the time rewrites the message. A light tick marks each choice.
- Outside the arrival window, a warning appears above the button and doesn't block it.
- Coming back from Messages shows "On the way, about 10:25 AM" with Change time.
- iPhone reports whether the text was sent. Android doesn't, so Shadetree records only that it was opened.

**Arrive.** Address and contact buttons, the way in, what to do, past visits, Start visit.

- No access notes: the card is hidden, not empty.
- Starting gives a firm haptic, and the button becomes Finish visit.
- Another day's visit asks "Start anyway?" first.

**Mark up a photo.** The photo fills the screen, with four tools below.

- A mark can be dragged or deleted until the photo is saved.
- Close asks before throwing away marks.
- Red with a white edge, so it shows on grass and brick alike.

**Quote with no signal.** Lines, Add service, Photo, a note, the total, Ready for review.

- Swiping a line removes it, with Undo. Edit offers the same without swiping.
- Empty: recent services as large buttons.

**Client: who is coming.** The client's own page, on their own phone. Who is on the way and when, today's work, the approved price, Call and Text.

**New work on site.** Name, mobile, address, a dictated note and a photo. Send to the office is the main button; Quote it now appears for people who can draft quotes.

## Change the job, get a yes

**Change the job.** The added work with its photo, a reason, and three totals.

- No service fits: a custom line with a name and a price.
- While another change waits: "Waiting for Rosa's answer" replaces the button.

**Hand over the phone.** One instruction and one button. This pause lets the technician check the total before the client sees it.

**Client approves.** Business name, the work, totals, name, signature, agreement, Approve.

- Approve turns on once all three are filled. Tapping it early points to what's missing.
- The signature box holds still while drawing, so the page can't scroll away.
- No thanks asks for an optional reason.
- Clear sits apart from Approve.

**Hand it back.** Thanks the client and names the technician. "We emailed you a copy" shows only if it was sent; otherwise, the client can have the link texted.

- Success haptic, strong enough to feel as the phone changes hands.

## Do the work, get paid

**Do the work.** Running timer, work lines, the checklist, before and after photos with the camera on each, a note with a large microphone, Finish visit.

- Checking a line gives a light tick. Unchecking needs no confirmation.
- While listening, the microphone fills and the words appear live.

**Before you leave.** The checklist: large boxes, Needed under the ones that matter, a camera where a photo is asked for.

- No checklist on the service: the row isn't shown.
- "Anything to tell Rosa?" goes on her visit page, and only if it's filled in.

**Check the bill.** Work, discount, tax, deposit and what's left to pay.

- Fully covered by the deposit: "Nothing to pay", and the button becomes Send receipt.
- Add a discount shows only for office access.

**Collect.** The amount and the ways to pay, turned toward the client.

- Tap to Pay opens the phone's own payment screen. Shadetree can't redesign it.
- Payments not set up: Tap to Pay and Pay on their phone are hidden, and the owner sees "Set up card payments".

**Paid.** Amount, card and time, then receipt choices. Success haptic and, unless muted, a sound.

## When things go wrong

- **Waiting to send** lists each item by client. A refused item says what happened and has one button to settle it.
- **Approval with no signal** keeps the change and points back to work already agreed.
- **Card declined** leads with "Nothing was charged" and leaves every other way to pay open.
- **Nothing booked today** shows what's coming.

## The owner's side

**Where the team is.** Team or Stops over one map, and a list of people with what they're doing and how fresh it is. Tapping a person offers Call and their next visit. The list says everything the map does.

**What technicians can do.** Five switches, each in plain words, with no mention of permissions or roles beyond the title.

## iPhone and Android differences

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
