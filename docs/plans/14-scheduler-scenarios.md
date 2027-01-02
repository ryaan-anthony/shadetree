# 14 · Scheduling scenarios

> **Proposal, 2027-01-01.** The situations behind [14-scheduler](14-scheduler.md). Written from
> general dispatch practice, the competitors read there, and Shadetree's code at `75eaa98`. They
> haven't been checked with working schedulers. Priorities are suggestions, not owner decisions.

## How to read it

Every booking is two questions: **how did it arrive** (groups A to L) and **what does it meet on the
calendar** (groups M to T, with no S, which is for requirements). Real calls mix one of each: "a returning client texts" (F) and "there's no
gap this week" (M).

- **Should do** starts with where it happens: **List**, **Map**, **Openings**, **Waiting** (Needs
  scheduling) or **Late**. S numbers are requirements in [14-scheduler](14-scheduler.md).
- **Phase:** 1 the day list, 2 the map, 3 running late, 4 later. **Now** means it already works.
- **Priority:** **Must**, **Should** or **Later**.
- "Without software" is what we expect, not something we measured.

## How the work arrives

### A. Phone call

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| A1 | New caller wants a mow, on the line now | "I'll check and call you back" | Look at the grid, add a client, then a job, then a visit | **Openings** from an address and a length, before the client exists (S13, S21) | 1 | Must |
| A2 | Caller asks "do you come out my way, and when?" | Picture the map, guess | Towns on blocks, nothing more | **Openings** name who is near that day; **Map** shows it (S16, S22) | 1, 2 | Must |
| A3 | Owner answers on a job, one hand free | Writes on a hand or a receipt | The list by day works; booking takes several pages | **Openings** on a phone: one field, three answers (S7, S13) | 1 | Must |
| A4 | Caller only wants a price first | Note to go look | Log a request, assign a site visit from it | **Waiting** holds the request; openings book the site visit (S5) | 1 | Must |
| A5 | Caller wants "Saturday or after 5" | Say no, or work late | Off-hours booking warns, and can go ahead | **Openings** keep to hours; **Pick a time** for the exception (S19) | 1 | Should |
| A6 | Two calls at once, both want Thursday at 2 | First one written down wins | Second booking warns of the overlap | Booking an opening someone just took refreshes the three (S18) | 1 | Should |
| A7 | Caller says "let me ask my husband" | Pencil it in, forget it | Nothing holds a time | A held time that lapses (question 6) | 4 | Later |

### B. Text message

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| B1 | "Can you do my yard this week?" from a known number | Scroll the thread, answer later | Nothing links a text to a client | Find the client, open openings, answer from the same phone (S13) | 1 | Must |
| B2 | A text with a photo and an address, no name | Saved in the phone's photos | Request by hand | **Openings** from the address; name later (S21) | 1 | Should |
| B3 | Client texts "running behind, come later?" | Call the crew | Move the visit | **List**: openings for a booked stop, later today only (S13, S35) | 3 | Should |
| B4 | Client texts in Spanish | A family member answers | The app is in English; NTF-09 texts wait for PLT-24 | Short words now, the client's language later | 4 | Should |

### C. Web form

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| C1 | Request with "As soon as possible" | Not applicable | Badge on the request, and in its alert | **Waiting** shows it and says so (S5, S6) | 1 | Must |
| C2 | Request while everyone is on the road | Seen at night | Alert, then open Requests, then the schedule | Alert, then **Waiting** on the same page as the day (S5) | 1 | Should |
| C3 | Address far outside where they work | Drive out once and regret it | Nothing says it's far | **Map** shows it; openings say how much more driving (S17) | 2 | Should |
| C4 | Same person sends the form twice | Two notes on the desk | Client is matched; two requests | **Waiting** shows both under one name | 1 | Later |

### D. Email

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| D1 | Landlord emails a list of small jobs at one address | Print it | One job, or several by hand | One **Openings** search for the whole length | 1 | Should |
| D2 | Client emails to change next week's day | Retype it on the calendar | Move the visit; they get the email | **List**: openings for that visit, then the usual email (S18) | 1 | Should |

### E. Referral or walk-up on site

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| E1 | Neighbor walks up: "can you do mine too?" | Do it now if there's time | Technicians can't make a job while quotes are on | **List** shows the next promise, so the crew knows if 40 minutes fit (S10) | 1 | Should |
| E2 | Three neighbors want the same day for a lower price | Same-day scribble | Three jobs, three visits | **Map**: the three are one cluster (S26); openings find the same person | 2 | Should |
| E3 | Referral with a name and a number, no address | Call back for it | Works, no place on the schedule | **Waiting** as "No address yet"; openings by time only (S17) | 1 | Must |

### F. Returning client

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| F1 | "Same as last spring" | Dig out the old invoice | Past jobs on the client page | **Openings** with last time's length | 1 | Should |
| F2 | Wants the same person as before | Remember who went | Choose them on the form | **Openings** for one person only (S13) | 1 | Must |
| F3 | Has three properties, wants one of them | Ask which | Properties on the client | Choose the property first; its town or pin is used (S13) | 1 | Should |

### G. Recurring work

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| G1 | Weekly mow starts in the growing season | Written on a route sheet | Repeat on a quote, or on a job with quotes off | First date from openings, then it repeats as now | 1 | Should |
| G2 | New weekly client near an existing route day | Add to the Tuesday sheet | Pick the first date by eye | **Map** and openings show the day someone is already close (S16) | 2 | Must |
| G3 | Client skips one week | Cross it out | Skip the occurrence | The freed time shows as open (S10) | 1 | Should |
| G4 | Holiday falls on a route day | Move the whole day by hand | Closure warns; drag each visit | Move a whole day at once | 4 | Later |
| G5 | Too many stops on one day, too few on another | Feels wrong, stays wrong | Booked hours per person for the period | **List** hours per person; **Map** shows the far stop to move | 2 | Should |

### H. Quote approved

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| H1 | Client approves online at 9 PM | Found in the morning, or not | Job made, in Needs scheduling and on Home | **Waiting** by age, with "Approved Friday" (S6) | 1 | Must |
| H2 | Approved, and jobs aren't made automatically | On the desk | "Work not booked" on Home only | In **Waiting** too (S5) | 1 | Must |
| H3 | Approved for three days' work with two people | Look for a clear run | Book a range; each day warns on its own | **Openings** offer a first day with the next days free | 4 | Should |
| H4 | Approved, waiting on materials | Sticky note | Sits in Needs scheduling | "Not before" a date, then it appears | 4 | Later |
| H5 | Deposit not paid yet | Hold the date in your head | Deposit shows on the job | **Waiting** says "Deposit due" | 4 | Later |

### I. Change order or extra visit

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| I1 | Crew finds more work and needs to come back | Text the office | Job is In progress with nothing booked, so it isn't in Needs scheduling | **Waiting** holds it once they say so (S5, question 5) | 1 | Must |
| I2 | Extra hour approved on the spot | Stay, and be late for the next one | Change order; later stops unchanged | **Late**: "How much longer?" shows who it affects (S32) | 3 | Must |
| I3 | Part arrives Thursday, finish then | Remember | Add a visit from the job | **Openings** from Thursday on | 1 | Should |

### J. Callback or warranty

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| J1 | "The leak is back" | Squeeze it in, unpaid | Make a job at no charge | **Openings**, soonest first, same person if free (S13, S16) | 1 | Must |
| J2 | Missed a strip along the fence | Whoever is nearest goes | No way to see who is near | **Map**: nearest person's day, 15 minutes of work | 2 | Should |
| J3 | Client unhappy, asks for anyone but Marcus | Remember it | A note on the client | Choose people to leave out | 4 | Later |

### K. Emergency

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| K1 | Burst pipe, water running | Call everyone until one answers | No view of who can be free first | **Openings** for today: soonest, and who it makes late (S20) | 3 | Must |
| K2 | Emergency takes Leo off his afternoon | Call his three clients | Move each visit | **Late**: his later stops, each with a message ready (S33) | 3 | Must |
| K3 | After hours, one person on call | They just know | Nothing marks who is on call | Filter to that person; on-call isn't modelled | 4 | Later |
| K4 | No heat, an older client, freezing night | Goes to the front | ASAP badge on a request | **Waiting**: ASAP first, then age (S6) | 1 | Should |

### L. Property manager, many at once

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| L1 | 12 units in one building, any day this week | One line on the board | 12 jobs, or one job with many visits | **Map**: one pin with a list (S26); openings for the total time | 2 | Should |
| L2 | Tenant must be told, landlord pays | Two phone calls | Messages go to the client | Out of this plan; note it on the visit | 4 | Later |
| L3 | Batch of turnovers due by the 1st | Work backward on paper | Date on each job's notes | "By" a date in openings (S13) | 1 | Should |
| L4 | Gate code differs by building | In someone's phone | Access notes on the property | Shown when a stop is opened | 1 | Should |

## What it meets on the calendar

### M. Is there room?

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| M1 | A gap today, close by | Notice it if you're lucky | The gap is blank space on the grid | **List** names it, **Openings** offers it (S10, S16) | 1 | Must |
| M2 | A gap today, wrong side of town | Take it, lose an hour driving | Same as any gap | Openings say "About 31 min more driving" (S17) | 2 | Must |
| M3 | No gap today, room this week | Flip pages | Click through days | **Openings** across the next 14 days (S15) | 1 | Must |
| M4 | No room for two weeks | "We're booked up" | Page week by week | Says the first opening after that (S15) | 1 | Should |
| M5 | Fits only if they finish 45 minutes late | Ask the crew | Off-hours warning on booking | Nearest miss, with its cost (S20) | 1 | Should |
| M6 | Three short stops promised "8 to noon" | Normal; done every day | Warns of overlap on each | Laid out in order, no false warning (S14, question 12) | 1 | Must |
| M7 | Work needs 3 hours and the gap is 2 | Split it or push it | Overlap warning | Only gaps that really fit are offered (S14) | 1 | Must |

### N. Where is it?

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| N1 | Two doors down from a booked stop | Great, if anyone notices | Same town on both blocks | Comes first: "No extra driving" (S16) | 2 | Must |
| N2 | Between two stops already booked | Experience | Not shown | Measured as added driving, not distance from the shop (S16) | 2 | Must |
| N3 | Across a bridge that looks close | Locals know | Not shown | Straight line is wrong here. Says "about"; **Map** shows the water | 2 | Should |
| N4 | New street the lookup doesn't know | Call for directions | Maps app opens with the typed address | "Not on the map", drop the pin by hand (S27) | 2 | Should |
| N5 | Pin lands on the wrong side of a farm | Drive around | No pins | **Move pin**, and it's remembered | 2 | Should |

### O. Who can go?

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| O1 | Needs two people for a lift | Line up two calendars | Choose both; each is checked for overlap | **Openings** when both are free | 4 | Should |
| O2 | Only Priya has the license | Know it | Choose her | **Openings** for her only (S13) | 1 | Must |
| O3 | Nobody assigned, visit is tomorrow | Found at 7 AM | Counted above the schedule, with **Show them** | In **Waiting**, and **Find someone** (S5) | 1 | Must |
| O4 | New hire can only ride along | Pair them up | Put both on the visit | One pin with both initials | 2 | Later |
| O5 | The owner is also the crew | All in one head | Works | Opens on their own day, openings for the whole team | 1 | Should |

### P. When can the client?

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| P1 | Home only after 3 | Write "after 3" | Free text on the request | "Afternoons" narrows the openings (S13) | 1 | Must |
| P2 | Shop closed Mondays | Remember | A note | Days to leave out | 4 | Later |
| P3 | Baby asleep 1 to 3 | Note | Instructions on the visit | **Pick a time** (S19) | 1 | Later |
| P4 | Wants an exact time, not a window | Promise and hope | Exact start or window | Openings say how wide a promise the day can hold (S17) | 1 | Should |

### Q. The day goes wrong

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| Q1 | A job runs 45 minutes over | The next client waits | Nothing notices | **Late**: who, how late, and a text ready (S29 to S33) | 3 | Must |
| Q2 | Running over, but inside every window | Worry for nothing | Nothing | Says everyone is on time, tells nobody (S30) | 3 | Must |
| Q3 | Two people late at once | Chaos | Nothing | Both in the line above the day, worst first | 3 | Should |
| Q4 | Late client was told, then it slips again | Second apology | On my way can be updated by the crew | Listed again after 15 more minutes (S34) | 3 | Should |
| Q5 | Late and the client has no phone | Keep trying | Moving the visit emails them | **Email Walt** (S33) | 3 | Should |
| Q6 | Crew forgot to press Start | Call them | Status stays Scheduled | Office says **Running late** by hand (S36) | 3 | Must |
| Q7 | Marcus calls in sick at 7 AM | Call all his clients | Filter to him, move each visit | **List**: his stops, each with **Send someone else** (S35) | 3 | Must |
| Q8 | Truck breaks down at stop two | Same, and a tow | Same | Same as sick, for the stops left (S35) | 3 | Should |
| Q9 | Traffic shuts the highway | Guess | Nothing | "How much longer?" covers it; no live traffic (S32) | 3 | Later |
| Q10 | Rain all day | Push everything a day | Drag each visit | **List** first: who is affected. Later: move the day, one message each | 4 | Should |
| Q11 | Rain until noon only | Shuffle | Drag | Anytime stops reordered by hand (S11) | 1 | Should |

### R. The day opens up

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| R1 | Client cancels at 2:30 | Crew goes home early | The space is blank | The gap shows, and **Waiting** is right beside it (S5, S10) | 1 | Must |
| R2 | Finished an hour early | Crew waits for a call | Visit is completed early | **Map**: what's waiting near them (S22) | 2 | Must |
| R3 | No-show, or a locked gate | Wait 15 minutes, leave | Cancel or move the visit | **Send someone else**, or back to **Waiting** with a reason (S5) | 3 | Should |
| R4 | Client asks to be sooner if anything opens | A list in a notebook | Nothing | A "sooner if possible" mark, shown when a gap opens | 4 | Later |

### T. Bigger than one visit

| # | Situation | Without software | Shadetree now | Should do | Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- |
| T1 | Painting for four days | Block the week | A range makes one visit a day | Each day in the list; openings give the first day | 1 | Should |
| T2 | Day three rains out, days four and five shift | Redraw the week | Drag each | Move the rest of the job by a day (06-jobs D6) | 4 | Later |
| T3 | Dinner service runs past midnight | Write it on both days | Drawn on its start day | Same, and the next morning's start takes it into account | 4 | Later |
| T4 | Two locations in two time zones | Two boards | Location filter; each on its own clock | Same filter for list and map, zone named | 1 | Should |
| T5 | Dispatcher can't see requests | Told "Priya's busy" | Busy blocks, no details | Busy in the list, never on the map, no distance (S12) | 1 | Must |

## The ten the design must get right

If these work, most of the rest follow. If one fails, a scheduler goes back to the whiteboard.

| | Scenario | Why it's here | Requirements | In the mockup |
| --- | --- | --- | --- | --- |
| 1 | **A1** A new caller, on the line | It wins or loses the job | S13, S16, S17, S21 | Planning: press Rosa Delgado |
| 2 | **M3** No gap today, room this week | The most common answer to a call | S14, S15, S18 | Planning: press Martin Reed. Thursday beats today |
| 3 | **N2** Near a stop already booked | Driving is unpaid time | S16, S17, S22, S23 | Planning, Map: choose Rosa's first opening |
| 4 | **M6** Short stops in one long promise | How lawn, pest and cleaning days are really booked | S14, question 12 | Not drawn |
| 5 | **H1** A quote approved overnight | The money is already won | S5, S6 | Planning: Martin Reed waits |
| 6 | **I1** The crew has to come back | It disappears today | S5, question 5 | Not drawn |
| 7 | **Q1** A job runs over | The call every owner dreads | S29 to S34 | Running late: **See who to tell** |
| 8 | **Q2** Over, but everyone is still on time | Crying wolf teaches people to ignore it | S30 | Running late: choose 15 min |
| 9 | **Q7** Someone is sick | The worst morning of the month | S35 | Running late: **Send someone else**, for one stop |
| 10 | **R1** A cancellation opens a slot | Turns a loss into a booking | S5, S10, S16 | Planning: open hours beside the waiting work |

## Patterns across them

- **Openings do the most work.** They answer more of these than the list, the map or the waiting work do.
- **Waiting work has to be complete.** If one kind of it lives on another page, the page can't be trusted.
- **Two inputs cover most calls:** where, and how long. Person and time of day cover most of the rest.
- **The map matters most when the scheduler is new**, or covering for someone. An owner with ten years
  in one town already has it in their head. The list and openings have to carry that owner.
- **A late day is the same problem as a sick day:** stops that need a new time or a new person. One
  panel handles both.
- **What we leave out is mostly setup:** skills, zones, shifts and on-call. Each can wait until
  businesses ask for it.

## Gaps in this catalogue

- It's weighted to home services in the US. Mobile groomers and detailers may differ.
- Nothing here has been counted. How often each happens, by trade, needs real schedules or interviews.
- Crews who change members through the day aren't covered.
