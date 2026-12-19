# 06 · Jobs & scheduling

## Purpose

Turn approved work into scheduled visits, make sure the right person shows up at the right
place, and let technicians record that the work is done — from their phone.

## Current state

Nothing implemented. Unused tables exist for staff weekly availability and business hours per
location. The original plan focused on client self-scheduling, calendar sync, and route
optimization before basic scheduling existed.

## Requirements

### Jobs
- **R1** A job is created from an approved quote (copying client, property, line items) or
  directly (for work agreed by phone). A job belongs to one client and one property.
- **R2** Job statuses: Unscheduled → Scheduled → In progress → Completed, or Cancelled. Status is
  mostly derived from its visits.
- **R3** Job page shows client & property, line items, notes, attachments/photos, visits, and
  links to the originating quote and resulting invoice(s).
- **R4** Completing a job prompts creating an invoice (07-payments).
- **R17** An approved quote's lines, or parts of their quantities, can be shared among several
  jobs. Across a line's jobs that aren't cancelled, the quantity never exceeds the line's;
  completing a job is final (its quantity becomes what was done), and cancelling one frees its
  quantities. Billing is 07-payments R17; changing an approved quote is 05-quotes R23.
- **R18** A recurring quote, approved once, produces a job per occurrence from the same lines,
  each billed when completed.
- **R19** Technicians track time on client work (a visit or its job), rounded as the business
  sets; on hourly lines, tracked hours are what's done and billed. Timesheets and payroll aren't
  in scope.
- **R20** With Quotes off, a job agreed by phone repeats as a recurring quote does (R18); the
  client's "Your schedule" email is the record of the agreement (#650).

### Visits
- **R5** A job has one or more visits. A visit has a date, either a start time or an arrival
  window (e.g. 9–11am) or "anytime", an estimated duration, and assigned members (zero or more).
- **R6** Visits can be rescheduled, reassigned, and cancelled. Changes are recorded.
- **R7** Visits warn (not block) when they fall outside business hours, on a closure, or overlap
  another visit for the same member.

### Calendar
- **R8** Staff calendar with day and week views, filterable by member; an "unscheduled" list of
  jobs needing a visit. Works on phones (agenda-style list) and desktops (grid).
- **R9** Rescheduling from the calendar is fast (drag on desktop; quick edit on mobile).

### Technician day
- **R10** A technician sees "My day": today's (and upcoming) visits in order, each with client
  name, property address (tap to open maps), access notes, tap-to-call/text, job line items and
  notes.
- **R11** From a visit, a technician can mark start and complete, add notes, and attach photos
  (count/size limited). Completion time is recorded.
- **R12** Technicians cannot see prices or invoices unless the business allows it (setting).
- **R15** Request follow-ups (site visits and calls, 04-clients R18) sit on My day and the staff
  calendar next to job visits, and are moved and reassigned the same ways.
- **R16** People who schedule but can't see requests see others' follow-ups as anonymous "Busy"
  time, so they can plan around them without seeing the requests.

### Client communication
- **R13** The client receives a confirmation when a visit is scheduled or changed or cancelled,
  with a client link showing date/window, address and business contact; and a reminder the day
  before (email).
- **R14** Business can turn each of these messages off.
- **R20** An assignee can tell the client they're on the way, with an arrival time, from My day:
  an email and a card on the client's visit page, showing who's coming when team profiles are
  shown (02-accounts R16). Off unless the business turns it on (owner request, 2026-11-22).

### Owner UI/UX audit (2026-12-19)
- **R21** The schedule shows a window visit's arrival window apart from its work, and its
  client and job can be read on the block.

## Decisions

| # | Decision | Rationale |
| --- | --- | --- |
| D1 | Staff-driven scheduling first; client self-booking is backlog. | Original MVP list already deferred self-booking; it needs availability modeling. |
| D2 | Arrival windows are first-class. | How most home-service businesses actually schedule. |
| D3 | Conflicts warn, don't block. | Small teams double-book deliberately; blocking frustrates. |
| D4 | No per-member weekly availability at launch. | Only needed for self-booking; business hours suffice for warnings. |
| D5 | No two-way calendar sync; a read-only calendar feed is backlog. | Two-way sync is a support burden. |
| D6 | Shifting many visits at once (a weather delay) is later; dragging each visit is enough for now (owner, 2026-12-01, #503). | Small teams have few visits a day; a bulk move needs one client email and one undo to be safe. |
| D7 | Custom fields on jobs: not for Free (nor the retired Starter, #615); revisit for Pro or Business (owner, 2026-12-01, #503). | Keeps the job page simple for 1 to 10 person businesses. |
| D8 | A job whose items come to more than its approved quote shows a plain notice on the job and its invoices; a price raised is billed on the final invoice (owner, 2026-12-01, #505). **Amended by #642 (owner, D2, 2026-12-12):** on a quote's job, a line the quote doesn't have (added on site, or by the office with Edit items) isn't billed, nor in the job's Value, until the client approves it in a change order (QTE-10) or staff record their phone approval; a "Billed as used" service the quote shows (CAT-03) bills as used. A recurring quote's occurrences and jobs without a quote bill as entered. | One rule for every extra, whoever adds it, so the client always sees what they approved; as-used extras like chemicals don't need asking every visit. |
| D9 | A quote's job is valued as its invoices will bill it: after its share of the quote's discounts, so its live jobs and the work not in a job add up to the quote's total; each job matches its own invoices to within a cent (owner, 2026-12-01, #507). How the shares are split and tax rounded: [ADR 0031](../adr/0031-job-values-share-the-quote.md). | The Value is a number the customer will actually be billed. |

## Specifications

| ID | Title | Milestone | Depends on |
| --- | --- | --- | --- |
| [JOB-01](../specs/jobs/JOB-01-jobs.md) | Jobs | M3 | QTE-05, CLI-01 |
| [JOB-02](../specs/jobs/JOB-02-visits.md) | Schedule visits | M3 | JOB-01, ACC-04, CAT-06 |
| [JOB-03](../specs/jobs/JOB-03-calendar.md) | Staff calendar | M3 | JOB-02 |
| [JOB-04](../specs/jobs/JOB-04-technician-day.md) | Technician day view | M3 | JOB-02 |
| [JOB-05](../specs/jobs/JOB-05-visit-notifications.md) | Visit confirmations & reminders | M3 | JOB-02, NTF-01, PLT-12 |
| [JOB-06](../specs/jobs/JOB-06-requests-on-my-day.md) | Request follow-ups on My day | M6 | CLI-07, JOB-04 |
| [JOB-07](../specs/jobs/JOB-07-requests-on-calendar.md) | Request follow-ups on the calendar | M6 | CLI-07, JOB-03 |
| [JOB-08](../specs/jobs/JOB-08-busy-blocks.md) | Busy blocks for schedulers without requests | M6 | JOB-07, ACC-07 |
| [JOB-09](../specs/jobs/JOB-09-jobs-as-parts-of-a-quote.md) | Jobs as parts of a quote | M6 | JOB-01, PLT-11, PLT-14 |
| [JOB-10](../specs/jobs/JOB-10-recurring-jobs.md) | Recurring jobs | M6 | JOB-09, PAY-06, JOB-02, QTE-09, QTE-01 |
| [JOB-11](../specs/jobs/JOB-11-time-tracking.md) | Time tracking | M6 | JOB-09, JOB-04, PAY-06, QTE-10 |
| [JOB-12](../specs/jobs/JOB-12-on-my-way.md) | "On my way" with arrival time | M6 | ACC-09, JOB-04, JOB-05, NTF-03, CLI-05 |
| [JOB-13](../specs/jobs/JOB-13-repeat-a-job.md) | Repeat a job without a quote | M5 | ACC-11 |
| [JOB-14](../specs/jobs/JOB-14-schedule-blocks.md) | Schedule: blocks that show the work | M3 | JOB-03 |

## Backlog (M6)

- Client self-scheduling after approval (needs member availability and time off).
- Recurring jobs (weekly mowing, monthly pest control): specified as JOB-10, the first M6 item.
- Read-only calendar feed (ICS) per member.
- Materials used per visit (time tracking is JOB-11).
- Route ordering for a day's visits.
- Checklists per service.
- Move all later visits of a job or a day by N days (D6).

## Open questions

1. Should jobs without a quote be allowed on the Free plan? Recommend yes — usage is metered on
   quotes, and blocking jobs would push users away.
2. Do completed visits capture a client signature on-site? Recommend backlog.
3. Should visit reminders be on by default? Recommend yes for email.
4. Photos per visit: limit and retention per plan — owned by 09-billing and PLT-01 storage ADR.
