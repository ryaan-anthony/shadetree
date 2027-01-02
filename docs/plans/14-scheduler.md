# 14 · The scheduler: the day as a list and a map

> **Proposal, 2027-01-01.** Research and a design for the owner to decide on. What the owner has
> said is in [What the owner said](#what-the-owner-said), and nothing else here is a decision.
> Product choices are in [Open questions](#open-questions), each with a recommendation. No specs or
> issues exist for this yet. It builds on [06-jobs](06-jobs.md), and doesn't replace it.

**Read with:** [88 scheduling scenarios](14-scheduler-scenarios.md) and the clickable mockup,
[`schedule-day.html`](../mockups/app/schedule-day.html).

## In short

Someone calls. The person who answers has to say *when*, and say it before the caller tries the next
number. Then the day goes wrong, and the same person has to work out who to call. Those two moments
are the scheduler's job, and Shadetree helps with neither today. It stores the answer once they've
worked it out.

Four things to build, in this order:

1. **One list for the day**, with everything waiting to be booked beside it.
2. **Openings**: pick something to book, see the three best times, book one.
3. **The map**: the same day, on a map, with the waiting work on it.
4. **Running late**: who won't be reached in time, and a text ready for each.

## What the owner said

Said by the owner, 2027-01-01 unless noted:

- The scheduler isn't well represented today. Meet business users where they are and make their
  lives easier. This could be what sells people on the app.
- A scheduling map that shows all stops, filtered by who's assigned, and where unscheduled work is.
  It should help a scheduler estimate when someone can fit work in, and see whether later clients
  need to hear about a later arrival.
- Live team location for the owner and the roles they choose. That's in the mobile app plan (#817).
- Texts go from the business's own phone, with the words filled in, on every plan
  ([NTF-09](../specs/notifications/NTF-09-client-texts.md)).
- Small cash businesses come first. Low setup, easy to use. Many clients have only a phone number.
- Suggested openings are on every plan, Free included.
- Schedule conflicts warn and never block ([06-jobs](06-jobs.md) D3).

[00-vision](00-vision.md) puts "dispatch/route optimization" out of scope, and
[JOB-03](../specs/jobs/JOB-03-calendar.md) lists a map view as out of scope. The owner's request for a
map replaces the second. The first still holds here: this plan suggests openings and never reorders
anyone's day. See question 1.

## Who the scheduler is

In a 1 to 10 person business this is rarely a job title. Three versions of the same person:

| | The owner who also works | The spouse or part-time office person | The dispatcher |
| --- | --- | --- | --- |
| Team | 1 to 3 | 2 to 6 | 5 to 10 |
| Where they are | In a driveway, on a phone, hands dirty | At a kitchen table, a few hours a day | At a desk, all day, on the phone |
| Role in Shadetree | Owner | Admin | Admin, or a custom role with scheduling and no office access |
| Hardest moment | Answering a call in the middle of a job | Knowing what the crew is really doing | Two people running late at once |
| Needs most | An answer in under a minute, one thumb | To trust the page without calling the crew | To see trouble before the client calls |

The phone version isn't a cut-down one. It's the one the smallest businesses will use.

### What they're trying to get done

Written as jobs to be done: the situation, what they want, and why.

- **J1.** When someone calls for work, I want to offer a time I can keep, so I win the job while
  they're still on the phone.
- **J2.** When I book something, I want it near where we'll already be, so the crew works rather than
  drives.
- **J3.** When I start the day, I want to see who is where and what isn't covered, so nobody is stood up.
- **J4.** When a job runs over, I want to know who it affects, so they hear it from me first.
- **J5.** When someone cancels or calls in sick, I want to fill the hole or cover the stops quickly.
- **J6.** When work is approved or a visit didn't finish it, I want it to wait somewhere I'll look, so
  it isn't forgotten.

### A day in the life

| When | What happens | How it's done without software | Where it hurts |
| --- | --- | --- | --- |
| 6:30 AM | Check today, tell the crew where to go | Whiteboard, a group text | The board is at the shop, the crew isn't |
| 7:15 AM | Someone is sick | Calls one by one | Which of their clients matter most, and who is near? |
| 9:40 AM | New caller: "when can you come?" | "Let me check and call you back" | The callback is where jobs are lost |
| 11:00 AM | A quote is approved | A note on the desk | Approved work waits, unseen |
| 1:05 PM | A job runs over | The tech texts, or doesn't | The next client finds out by waiting |
| 2:30 PM | A client cancels | A hole in the day | Nobody remembers who wanted to be in sooner |
| 4:30 PM | Plan tomorrow | Paper, a maps app, memory | The route lives in one person's head |
| 7:00 PM | Remind tomorrow's clients | Texts from a phone | Done today in Texts to send (NTF-09) |

**How sure this is.** The habits come from the owner's brief, general dispatch practice and one trade
article where a contractor describes running crews with
[a whiteboard, a group text and phone calls](https://www.contractormag.com/management/best-practices/article/55384083/the-hidden-operational-cost-of-manual-dispatching),
and says shops of three to five trucks struggle most. No schedulers were interviewed. Before
Phase 1 is final, watch five of them book a week, at least two of whom work in Spanish.

## What Shadetree does today

Checked in the code at `75eaa98`.

| The scheduler needs | Today | Gap |
| --- | --- | --- |
| See the day | Day and week grid, a column per person on a day for everyone; on phones, a list by day (JOB-03) | No list on a computer. On a phone the list isn't split by person. Neither has an order of stops or a street |
| Filter by person | One person, everyone, or Not assigned | Can't show two people of five |
| See what's waiting | "Needs scheduling" lists jobs with status Unscheduled, oldest first, 20 at a time | Only those jobs. Missing: open requests (they're inside **New visit**), approved quote work with no job (on Home), and a job whose first visit is done but needs another |
| Visits with no one on them | A count and **Show them**, above the calendar | Good. Not in the same place as the rest |
| Answer "when can you come?" | Look at the grid, press an hour, choose the job, fill in the form | No suggestions. It starts from an empty hour, but a caller starts from a job |
| Judge the drive | The town, on the block | No map, no coordinates, no drive time anywhere |
| Know a promise is at risk | Overlap warnings when booking or moving | Nothing during the day |
| Tell a client "we're late" | The person going can send **On my way** with a time (JOB-12), if it's switched on | The office can't send it. Moving the visit does tell them, but as "moved" |
| Text a client | Texts to send, only for clients with no email (NTF-09) | A client with both gets only the email, which is slow for "we're late" |
| Shift a rained-out day | Drag each visit ([06-jobs](06-jobs.md) D6) | Known, and later by decision |

**Window warnings get in the way.** A visit's time for overlap checks runs from the window's start to
its end plus the work. Three one-hour mows promised "8 AM to noon" to the same person all warn, though
the plan is fine. That's the normal way lawn, pest and cleaning routes are booked, so openings can't
be built on that check. They need to lay the stops out one after another (S14).

## What others do

Read on 2027-01-01. These are vendors' own help pages unless marked, so they say what a feature does,
not how well.

| Product | Day, list and map | Finding a time | Running late |
| --- | --- | --- | --- |
| [Jobber](https://help.getjobber.com/en/articles/new-schedule/) | Map is a drawer beside day, week or month. Pins take each person's color. Unscheduled visits join the map when their panel is open. **The new schedule has no list view** | Find a Time shows open slots, with drive from the stop before and to the next, and marks the shortest. Grow and Plus plans only. It [doesn't consider skills](https://community.getjobber.com/discussions/spring-feature-announcement/customer-q-does-the-find-a-time-feature-consider-employee-capabilities/2401) | A "late" filter; rescheduling offers a text or an email |
| [Housecall Pro](https://help.housecallpro.com/en/articles/14093813-optimize-by-drive-time) | Filter by person or tag | [Find a Time](https://help.housecallpro.com/en/articles/12167172-new-schedule-page-for-jobs-and-estimates) from drive time was announced; its state now wasn't confirmed | Reordering one person's day shows time saved, and offers to tell the clients. MAX plan only |
| [ServiceTitan](https://help.servicetitan.com/residential-s-r/docs/use-schedule-assistant) | Board plus map; [jobs with no one sit in a tray](https://help.servicetitan.com/docs/dispatch-board-faq-1), and only checked addresses show on the map | Ranks people by the driving a job **adds** to their route. Filters for skill, zone and open time | [An alert](https://help.servicetitan.com/docs/dispatch-pro-alert-management-and-settings-guide-in-servicetitan-max.md) when a start is expected after its window |
| [Workiz](https://help.workiz.com/hc/en-us/articles/28421142814737) | Not read | Suggests times near other booked jobs, by skill and availability. An add-on | Not read |
| [Service Autopilot](https://www.serviceautopilot.com/wp-content/uploads/2024/11/The-New-Dispatch-Board-User-Guide-2024.pdf) (lawn) | A grid with a map, pins by crew or day, draw a shape to select stops, a Waiting List | By hand, from the map | Not covered |
| [Skimmer](https://support.getskimmer.com/en/articles/16948869-the-schedule-map) (pool routes) | Pins numbered in route order; unassigned stops have another shape; the map follows the calendar's filters | By hand, from the pin | Not covered |

**What to take from it:**

- **Added driving is the right measure**, not distance from the shop. ServiceTitan defines it as the two
  new legs minus the one they replace. It's what an experienced dispatcher does in their head.
- **Waiting work belongs on the map.** Jobber, Skimmer and Service Autopilot all do this.
- **The list is undervalued.** Jobber dropped it and points people to a filter on the jobs list.
- **Finding a time is sold as an upgrade** by Jobber, Workiz and, for drive time, Housecall Pro.
  Offering it to a two-person business is an opening for Shadetree.
- **Nobody makes "who do I need to tell?" simple.** The pieces read treat late as a filter or an alert,
  or expect a big-company setup. This is the best chance to be better rather than equal. It's a
  reading of help pages, not a test of the products.
- **Color has to keep meaning something.** In
  [one Jobber forum thread](https://community.getjobber.com/discussions/job-details-scheduling/new-schedule/7376),
  two people who run schedules object that finished work turns gray, so they can't see who did it. Two
  people isn't evidence of much, but it costs nothing to avoid.

## Principles

1. **Start from the work, not from an empty hour.** The caller has a job. The app finds the hour.
2. **Three good answers, not every answer.** Each in words you could say on the phone.
3. **Never move anyone by itself.** It suggests, and a person presses the button.
4. **A promise and an estimate look different.** The promised time is what the client was told. The
   likely time is a guess, always labelled "Likely", and never saved over the promise.
5. **Works with nothing set up.** No zones, skills or shifts to enter first. Missing an address or a
   drive time makes an answer plainer, not impossible.
6. **Say "about".** An estimate that looks exact breaks trust the first time it's wrong.
7. **The list is the product. The map is another way to see it.** Everything can be done in the list.

## The day page

One page, two ways to see it. Same day, people, selection and actions. **List** and **Map** sit
beside the filters, next to today's **Day** and **Week**.

- **S1** Switching between List and Map keeps the day, the people shown, the selected stop and
  anything open beside them. The address in the browser says which, so it can be bookmarked.
- **S2** Show everyone, one person, several people, or Not assigned. (Today it's one or all.)
- **S3** A stop has the same mark everywhere: the person's initial and its place in their day ("M2").
  Color helps, and is never the only sign. Two people with the same initial get two letters.
- **S4** Select a stop in either view and it's selected in both, with its details beside them: when,
  who, where, the drive from the stop before, **Move**, **Open job**.
- **S5** "Needs scheduling" sits beside both views and holds everything waiting, oldest first:
  jobs with no visit, open requests with no follow-up, visits with no one on them (any day from today),
  approved work with no job, and jobs that need another visit (question 5).
- **S6** Each waiting item says who, what, about how long, and one useful thing: "Afternoons",
  "Approved Friday", "As soon as possible", "No address yet".
- **S7** On a phone, the waiting work is a third choice beside List and Map, **To book**, with its
  count. A selected stop or its openings slide up from the bottom, over the list or map.

## The list

- **S8** Grouped by person, then in order of the day. Each group says stops and hours booked.
  Not assigned comes last.
- **S9** Each stop shows the promised time, how long, the client, the work and the street. Nothing
  else until it's opened.
- **S10** An open hour or more between stops shows as a quiet line: "Open 1:30 PM, 2 h". It respects
  hours and closures. With no hours set, 8 AM to 5 PM is assumed and the page says so once.
- **S11** Anytime stops have a place in the order. They start after the timed stops, and a person can
  move one with **Move up** and **Move down**, or by dragging. Changing the order tells no client,
  because nothing was promised.
- **S12** Someone who schedules but can't see requests sees others' follow-ups as "Busy", with the
  time and person only, as on the calendar now ([JOB-08](../specs/jobs/JOB-08-busy-blocks.md)).

## Openings: fit it in

Press anything under Needs scheduling, or **New visit**, or **Send someone else** on a booked stop.

- **S13** It needs two things: how long, and where. Length comes from the job's services, as the visit
  form does now. Who and when are optional: "Marcus only", "afternoons", "by Friday".
- **S14** An opening is a place in someone's day where the work fits, the driving fits, every later
  promise is still kept, and they finish by closing. The stops are laid out one after another with the
  driving between them, rather than tested for overlapping windows.
- **S15** It looks at today and the next 14 days, for everyone who works visits. If nothing fits, it
  says when the first opening after that is.
- **S16** Three are shown, at most one per person per day, ranked by added driving plus a small cost for
  each day of waiting. The soonest is always one of the three. Labels: **Least driving**, **Soonest**.
- **S17** Each reads as a sentence: "Today, 1:15 to 2:15 PM. Leo, between Kim and Sunrise. About 6 min
  more driving." The window offered is only as wide as the day can really hold, up to two hours.
- **S18** Choosing one shows it in place, in the list and on the map, before anything is saved.
  **Book visit** saves it, with the same warnings and **Undo** as now. Then the client's text or email
  is ready, as NTF-09 and JOB-05 do.
- **S19** **Pick a time** opens the visit form as it is today. Openings never stand in the way.
- **S20** If nothing fits without breaking a promise, it says so plainly, and offers the nearest miss
  with its cost: "Thursday 3 PM, Leo. Finishes about 5:45 PM." It doesn't offer to move other clients.
- **S21** It works before the client exists. Type an address and a length while the caller is on the
  line, see times, then take their name.

**When the drive isn't known.** No address, or no pin yet: the opening is ranked by time alone and says
"Drive time not known". Before the map exists (Phase 1), it ranks by day and then by people who already
have a stop in the same town or ZIP code, and says "Also in Dunmore that day" rather than minutes.

**Busy time.** For someone who can't see requests, a follow-up blocks its time. The drive to or from it
is never shown or used in the ranking, because a distance would give away where it is.

**What it leaves out on purpose:** skills, zones, working shifts and swapping other clients around. Each
needs setup, and a 1 to 10 person business knows who can do what. Choosing a person covers it.

## The map

- **S22** Shows every stop of the day for the people shown, the waiting work, and the business's
  address. Waiting work is square with a letter, the same letter as beside the map. Stops are round.
- **S23** Lines join each person's stops in order. They're straight, because they show order, not roads.
- **S24** Finished stops are outlined and keep their person's color.
- **S25** Opens fitted to the day's stops. Moving the map never changes the filters.
- **S26** Stops too close to tell apart join into one pin with a count. Pressing it lists them. Several
  at one address (an apartment block) are one pin with a list, never a zoom that doesn't end.
- **S27** What can't be placed is counted under the map, "1 not on the map". Pressing it opens the
  item with **Add address**.
- **S28** If the map itself doesn't load, the page shows the list and says "The map isn't available
  right now." Nothing else depends on it.

## Running late

- **S29** Each of today's stops has a likely start: the later of its promised start and the likely end
  of the stop before plus the drive. A started visit uses when it started; a finished one, when it
  finished. If a stop is past its expected end and still open, its person is running late.
- **S30** A client needs to know when their likely start is after the end of their window, or 15 minutes
  or more after an exact time (the slack "On my way" already uses). Anytime stops count only when the
  day runs past closing. Running late but inside every window is not news: no one is listed.
- **S31** One line above the day says it: "**Marcus is running late.** Tom needs to know." with
  **See who to tell**. It goes away when everyone has been told or the day catches up.
- **S32** That opens the late stop, asks "How much longer?" (15 min, 30 min, 1 h, 2 h), and lists the
  stops after it: promised, likely, and on time or how late. Changing the answer changes the list.
- **S33** Each late client has their message ready and one button. **Text Tom** opens the phone's own
  messages app, as NTF-09 does, with the code to scan on a computer. **Email Walt** when there's no
  number. A client marked "Don't text" is offered email or a call.
- **S34** Telling someone doesn't change the promised time. The stop then says "Opened 1:05 PM".
  If the likely time moves 15 minutes or more past what they were told, they're listed again.
- **S35** **Send someone else** finds openings for that stop today, among everyone else. Openings that
  still keep the promise come first, so no message is needed.
- **S36** If nobody pressed Start, the page can't know. Any of today's stops offers **Running late**,
  so the office can say it after a call from the crew.
- **S37** Nothing is sent by itself, and the page doesn't alert anyone who isn't looking at it.
  Whether it should is question 8.

The mockup shows S1 to S10, S13 to S18, S22 to S24, S27 and S29 to S35, with one person shown at a time.
Not drawn yet: several people at once, anytime order, joined pins, **Move pin**, and starting
**Running late** by hand.

## Edge cases and states

| State | What happens |
| --- | --- |
| No stops | "Nothing booked this day", the next thing booked (as now), and the waiting work still beside it |
| Nothing waiting | "Nothing is waiting to be booked." |
| No address on a job | In the list and under Needs scheduling as normal. Counted under the map (S27) |
| The address can't be found | Same, with "We couldn't find this address". The scheduler drops the pin by hand |
| The pin is unsure | Shown with a dotted edge and **Check pin**. Never used silently as if it were right |
| The pin is wrong | **Move pin**: drag it, or type a better address. A moved pin is kept until the address changes |
| New subdivision, farm gate, side entrance | Same. A moved pin can be better than any address |
| No stop has a pin | Map offers the list, with one line saying why |
| Many stops (40 mows) | Joined pins (S26), person filter, and a list that stays quick |
| Two or more people on a visit | In each person's list and order. One pin with both initials. It starts when the last of them is free |
| Work over several days | Each day is its own visit, as now. Openings offer a first day, and say if the next days are free too |
| Recurring visits | Like any other. Moving one moves only that one, as now |
| A visit past midnight | Shown on its start day |
| Several locations | The map and list follow the location filter. Times are on the location's own clock, with the zone named when it differs. Driving between locations in different zones isn't worked out |
| Someone who has left the team | Their stops show in neutral, as now, and count as work to cover |
| Someone changed it meanwhile | Refused with the latest shown, as moving a visit does now |
| Technician | No access to this page. They use My day |
| Schedule without office access | List, map, openings and telling clients. No requests, no job links, others' follow-ups as Busy and never on the map |
| Support viewing as a member | Can look. Can't tell clients, as with "On my way" |
| Suspended business or unconfirmed sender | Can plan. Can't send |
| Past days | Can be looked at. No openings, no likely times |
| Over the Free plan's clients | The same message booking gives now. Looking is never blocked |
| No signal, on the website | The last page stays readable and says when it was loaded. Booking needs a connection. Real offline work belongs to the app plan |

## Live location, later

The app plan (#817) covers sharing, consent and who can see it. When it exists, it feeds this page in
two places only: a moving dot on the map for people allowed to see it, and a better likely time
(S29) for the next stop. Nothing here waits for it, and nothing here should assume it.

## Data and cost

Free has to cost almost nothing to serve. Three things could cost money.

### Turning an address into a pin

| Option | Cost | Can it be kept? | Notes |
| --- | --- | --- | --- |
| Google | [10,000 a month free, then $5 per 1,000](https://developers.google.com/maps/billing-and-pricing/pricing) | [30 days in general, with a narrow exception](https://cloud.google.com/maps-platform/terms/maps-service-terms?authuser=4) | **Can't be used with another company's map**, so it brings Google's map with it |
| [Geocodio](https://www.geocod.io/pricing/) | 2,500 a day free, then paid | Yes, its terms allow long-term storage | Covers the US, Canada, Mexico, Australia and New Zealand. Its page doesn't show the paid price |
| US Census geocoder | Free | Believed yes | US only, and often a guess along the street. From general knowledge, not checked for this plan |

**Recommend Geocodio**, once per address, kept, with a pin people can move. Look an address up when it
first gets a visit, a request or an opening search, not when it's imported: a business that imports
2,000 clients may visit 200. A Free business serves 10 clients a month, so 1,000 of them would be
roughly 10,000 to 20,000 lookups a month, inside the free allowance. Only the address is sent,
never the client's name. It's a new outside service, so it needs a line in the privacy policy.

### Drawing the map

| Option | Cost | Notes |
| --- | --- | --- |
| Google map | [10,000 loads a month free, then $7 per 1,000](https://developers.google.com/maps/billing-and-pricing/pricing) | 1,000 businesses opening it 3 times each working day is about 66,000 loads, so about $390 a month, mostly for people who pay nothing |
| A map file we host ([Protomaps](https://docs.protomaps.com/pmtiles/cloud-storage)) | Storage and requests only. Cloudflare R2 doesn't charge for bandwidth | Open street data, credit shown on the map. Shadetree already keeps files on R2 |

**Recommend the map file on R2.** No cost per view, no visitor data sent to a map company, and it fits the
site's strict content policy. The [whole world is about 120 GB](https://docs.protomaps.com/basemaps/downloads), and R2 charges
[$0.0185 a GB each month](https://developers.cloudflare.com/r2/pricing/) after the first 10 GB, so even that would be about
$2 a month. A US file is smaller. The first 10 million map reads a month are free. Not checked: how the
map code behaves under that policy. Try it for a day before Phase 2 starts.

### Drive time

| Option | Cost | How good |
| --- | --- | --- |
| Estimated from the straight line | Nothing | Good enough to rank openings in most towns. Wrong around water, highways and hills |
| Our own routing server on open street data | A server to run and keep updated | Real roads, no traffic |
| Google routes | [$5 per 1,000 after 10,000 a month; $10 with traffic](https://developers.google.com/maps/billing-and-pricing/pricing) | Best. Same rule about its own map |

Watch how fast lookups multiply. Three people over ten days with four gaps a day is 120 places to try and
about 240 new legs. If each leg is billed, that's over a dollar for one phone call.

**Recommend the straight line to start**: distance, times a factor for real roads, at a town speed, plus a
few minutes to park. Always "about". If people stop trusting it, price real roads for only the three
openings being shown. A fixed 15 minutes stands in where a pin is missing.

## Accessibility and language

- The list is the full equivalent of the map: same stops, same order, same waiting work, same actions.
  The map's name for screen readers says so. No one has to use the map for anything.
- Pins are buttons, reached with Tab in the same order as the list. Each says its mark, client,
  time and "running late". Lines and streets are hidden from screen readers.
- Every drag has buttons that do the same, as JOB-03 requires: **Move**, **Move up**, **Move pin**.
- Openings found, likely times changing and bookings are announced once, politely.
- Meets AA contrast. Person colors are checked against white text and never carry meaning alone.
- Targets are at least 44 px on a phone. Works at 360 px wide and at 200% zoom.
- Messages to clients follow the client's language when that setting exists (PLT-24, #604). The
  page's own words are short and plain, which also makes them easier to translate.

## Build order

Each phase is useful alone, and stopping after any of them is fine.

| Phase | What ships | Useful because | New cost |
| --- | --- | --- | --- |
| **1. The day list** | S1 to S21 without the map: list, several people, everything waiting in one place, openings by time and town | Answers the phone. Closes the gaps in Needs scheduling | None |
| **2. The map** | S22 to S28, pins people can move, added driving in openings | The owner's request. Openings get much better | Near zero |
| **3. Running late** | S29 to S37 | Stops the worst calls, and is the best chance to be better than the others | None |
| **4. Later, each on its own** | Move a whole day (weather), offer a client two times to choose from, hold a time, days by area, real-road driving, live location from the app | Ask for evidence first | Varies |

Phases 2 and 3 don't need each other, so they can swap or run side by side. Phase 3 without pins uses
the 15 minute allowance.

## How we'll know it works

Measured without client details. Set targets after two weeks of Phase 1, not before.

- Time from opening something waiting to booking it. Aim for under a minute, on a phone.
- Share of visits booked from an opening rather than the form, and which of the three was taken. If
  people always skip the first, the ranking is wrong.
- How long approved work waits before it has a visit.
- Of stops reached late, how many clients were told before their promised time passed.
- Pins moved by hand, as a share of all pins. High means the lookup is poor.
- Weekly use of the day page by people who schedule, and whether trials that use it stay.

## Decisions

| # | Decision |
| --- | --- |
| D1 | Suggested openings are on every plan, Free included (owner, 2027-01-01). |

## Open questions

| # | Question | Recommendation |
| --- | --- | --- |
| 1 | The vision puts "dispatch/route optimization" out of scope. Change that line? | Yes, to "automatic route optimization". Suggesting openings is in. Reordering a day by itself stays out |
| 2 | Which plans get the list, the map and running late? (Openings: D1) | Every plan, since they cost almost nothing. Anything with a cost per use, like real-road driving, on Pro and up |
| 3 | Is it a part of the Schedule page, or its own page? | Part of Schedule. **Day** opens as the list or map, and today's grid stays for **Week** and as a third choice on a day until we see whether anyone misses it |
| 4 | What opens first? | The list, then whichever that person used last |
| 5 | How does a job say it needs another visit? | When the last booked visit is completed, offer "Needs another visit" beside completing the job. It then waits with the rest. Needs a small change to JOB-04 |
| 6 | May a name and an address be enough to hold a time, before there's a job? | Later. A held time people forget is worse than none. First see how often bookings fall through |
| 7 | When a client has both an email and a phone, should "running late" be a text first? | Yes. They're waiting now, and email is slow. Keep NTF-09's order for everything else |
| 8 | Should the office be alerted when someone is running late? | Not at first. Show it on the page and on Home. An alert can come with the mobile app |
| 9 | Should "running late" appear on the client's visit page? | Yes, once they've been told, where "On the way" shows now |
| 10 | May we send client addresses to a lookup service? | Yes: the address alone, once, named in the privacy policy |
| 11 | Do people start from the business's address or from home? | The business's address, until someone asks. Home addresses are personal and need their own rules |
| 12 | Should overlap warnings stop firing for windows that fit one after another? | Yes, with the same layout as S14. It changes JOB-02's rule, so it's the owner's call |
