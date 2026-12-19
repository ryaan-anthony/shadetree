# Owner admin UI/UX audit: triage against main

The report ("Shadetree Business Owner Admin — UI/UX Audit", 2026-12-19) walked staging at
76251e83 as an owner on a Pro trial. It covered six workflows (Home, clients, quotes, jobs and
the schedule, invoices and payments, settings) at 1440 and 390 px in headless Chromium, and
made 26 findings.

This file checks each finding against `main` at b442e2b9 (2026-12-19), with the dev seeds in
headless Chrome at 1280 and 360 px:
- as `owner@example.com` (Oakline);
- as `new@example.com` (a brand-new business) for the setup checklist;
- in the code.

Technicians can't open any of the screens in the report except the quote builder, and nothing
there depends on role. What's still true is grouped into:
- PLT-25 to PLT-30 ([01-platform](../plans/01-platform.md) R31–R36);
- ACC-12 ([02-accounts](../plans/02-accounts.md) R18);
- CLI-08 ([04-clients](../plans/04-clients.md) R21);
- QTE-11 ([05-quotes](../plans/05-quotes.md) R24);
- JOB-14 ([06-jobs](../plans/06-jobs.md) R21).

None of the findings is a defect against a spec, and none is a security finding. The report's
scroll-height ratios were measured at 1440 × 900 and 390 × 844. Ours are measured at
1280 × 900 and 360 × 800, so the numbers differ a little.

**Status:**

| Status | Means |
| --- | --- |
| `Fixed (not reproducible)` | It was already right; the evidence says what we checked. |
| `Still true` | It holds as written. `(suggestion)` means it's an idea rather than a defect. |
| `Partly true` | Some of it holds; the evidence says which part. |
| `Conflicts with a decision` | It asks for something the owner already decided against; the evidence cites the decision. |

**Spec column:** `(question)` means the spec asks the owner to decide before (or while) it's built.

## Summary

| Status | Count |
| --- | --- |
| Fixed (not reproducible) | 2 |
| Still true (incl. 16 suggestions) | 44 |
| Partly true | 12 |
| Conflicts with a decision | 10 |
| **Total** (the 26 findings split into items, plus 4 new ones) | 68 |

## Findings

Paths are under `app/`. Line numbers are at b442e2b9.

| # | Finding | Status | Evidence | Spec |
| --- | --- | --- | --- | --- |
| D-1a | A new business's tour banner and setup checklist push the month's figures and Today's visits below the fold | Still true | New business: checklist card 702 px tall at 1280, 1,354 px at 360. Month figures start at 998 px (fold 900) and 1,712 px (fold 800). Page 1.63× / 3.00× the viewport. A set-up business only has the tour banner above them | ACC-12 |
| D-1b | Every checklist step has the same small Secondary button; nothing marks the next step | Still true | 10 equal buttons (`views/admin/dashboard/_setup_step.html.erb:17-70`, `_setup_try_it.html.erb:17`). The report's 9th step, Get paid online, only shows with a Stripe key | ACC-12 |
| D-1c | Collapse the checklist to progress and the next step, with the rest expandable | Still true (suggestion) | Today: a progress meter, then every step (`views/admin/dashboard/_setup_checklist.html.erb:24-40`) | ACC-12 (decision) |
| D-1d | Keep Today's visits above the checklist | Still true (suggestion) | INS-01's implementation notes (#289) chose "the setup checklist (ACC-05), then today"; no recorded owner decision. The checklist can already be hidden (`_setup_checklist.html.erb:8`) | ACC-12 (decision) |
| D-2a | Home has no page-level Primary; the only green button is the tour | Conflicts with a decision | PLT-14 Decisions: "Home has no page-level Primary. It's an overview" (owner, 2026-11-22) | ACC-12 (decision) |
| D-2b | "Nothing booked today" says "Book one from the schedule." with no button | Still true (suggestion) | `views/admin/dashboard/_today.html.erb:37-38`; the card header has a Tertiary "Schedule" link (:34) | ACC-12 |
| D-3a | Help and Notifications are icon-only with no hover tooltip | Still true | Accessible names but no tooltip (`views/layouts/app.html.erb:29,47`); 1280 and 360 | PLT-26 |
| D-3b | The sidebar's Collapse has no tooltip | Fixed (not reproducible) | `title="Collapse menu"` (`views/layouts/app/_sidebar.html.erb:36-37`) since #522, before the staging commit | — |
| D-3c | Visible text labels ("Help", "Alerts") in the top bar | Conflicts with a decision | PLT-23 Decisions: "Top bar layout unchanged, no logo" (owner, 2026-11-23); AC "keeps today's look and controls (Help, Notifications)" | — |
| C-1 | Add client is long, with Cancel and Add client only at the bottom | Still true (suggestion) | 1.98× the viewport at 1280, 2.64× at 360; actions at the end, not sticky (`views/admin/clients/_form.html.erb:81-88`). No staff form has a sticky action bar | PLT-27 |
| C-2a | No address autocomplete | Still true (suggestion) | CLI-01 Out of scope: "Address autocomplete/geocoding (backlog; may be added if cheap)" | — |
| C-2b | Email, phone and street address turn the browser's autofill off | Still true | `views/admin/clients/_contact_method_fields.html.erb:12` (`"off" : "off"`), `_property_fields.html.erb:15`. Settings → Business uses autofill tokens (`views/admin/businesses/edit.html.erb:97-112`). It may be meant to stop the owner's own details filling a client; nothing records why | CLI-08 (question) |
| C-2c | An invalid email gets no feedback when you leave the field, only on submit | Still true | Typed "bob@" and tabbed away, 1280 and 360: no message, no error state | PLT-27 |
| C-3a | "State or region (optional)" and "Postal code (optional)" wrap and push their boxes down | Still true | 1280: those labels are 37 px tall against 19 px, boxes 19 px lower; 4-column row (`_property_fields.html.erb:17-22`). Settings uses 3 columns and the country's wording, "State", "ZIP code" (`businesses/edit.html.erb:107-111`). Stacked at 360 | CLI-08 |
| C-3b | The editable Country field squeezes the row; hide it for the US | Partly true | It's a free 2-letter box (`_property_fields.html.erb:21`). The app supports ten countries (CAT-01), so it can't be hidden, but it could be Settings' country select | CLI-08 |
| C-3c | "Send invoices to this email" is unticked on the only email | Partly true | Unticked, but with none ticked invoices go to the primary email (`models/client.rb:183`). Only the wording misleads | CLI-08 (question) |
| C-4a | A one-letter typo in client search finds nothing | Conflicts with a decision | Substring match (`models/client.rb:72-77`). CLI-02: "substring matching at launch, on a trigram index (pg_trgm), which can also back similarity (typo) search later" | CLI-08 (question) |
| C-4b | No Tag filter in the bar | Fixed (not reproducible) | The Tag select shows once any client has a tag (`views/admin/clients/index.html.erb:17-23`); visible with the seeds. The report's account likely had no tags. Unlike C-4c, no decision records the hiding, but nothing is missing | — |
| C-4c | No Archived filter in the bar | Conflicts with a decision | Active/Archived tabs show once a client is archived (`index.html.erb:34-38`). PLT-19 AC: "'Archived' shows once something is archived"; PLT-19 Decisions: "Zero-count status tabs are hidden, except 'All' and the current one" (owner, 2026-11-22) | — |
| C-4d | The Contact column shows one contact, never the email under the phone | Still true (suggestion) | `views/admin/clients/_results.html.erb:65`. CLI-02 says the list shows the "primary contact" | CLI-08 (question) |
| C-5a | "Sort by" sits above its select, out of line with search | Partly true | The boxes line up at 1280; only Sort's visible label sits above, while search's is for screen readers only (`index.html.erb:11-27`) | PLT-26 |
| C-5b | Previous and Next show on a one-page list | Still true (suggestion) | Disabled but shown (`views/admin/shared/_list_pagination.html.erb:5-10`) on Clients, Quotes, Jobs and Invoices. Requests (`views/admin/service_requests/_results.html.erb:65`) and Support hide it | PLT-26 (question) |
| Q-1 | Builder totals stay at $0.00 and amounts at "—" until the autosave returns | Still true | Totals come only from the server's reply (`views/admin/quotes/update.turbo_stream.erb:2-6`) after a 700 ms pause (`javascript/controllers/quote_builder_controller.js:25`). Locally 3 lines and a $50 discount showed $0.00 for 0.95 s. QTE-01: totals "update live"; the QTE-01 mockup works them out in the browser. If the owner decides the wait isn't "live", this is also a bug against QTE-01 | PLT-28 (question) |
| Q-2a | Scrolled, the builder's sticky header hides behind the top bar | Partly true | The page header isn't sticky. The Totals card is: it sticks 24 px from the top (`views/admin/quotes/edit.html.erb:150`) under the 56 px top bar, so its title is hidden. Same in `invoices/edit.html.erb:124`, `quote_change_orders/edit.html.erb:55`, `businesses/_branding_tab.html.erb:78` | PLT-26 |
| Q-2b | On a phone, Send is at the top and Totals at the bottom of a long page | Still true | 360: 4.51 screens; Totals at 3,304 px, Send quote at 180 px. The QTE-01 mockup has Send in the Totals card and a sticky phone bar (`docs/mockups/app/quote-builder.html:153,164-165`) | PLT-28 (question) |
| Q-2c | The footer says "Send it from the top of the page when it's ready." | Still true | `views/admin/quotes/edit.html.erb:175` | PLT-28 |
| Q-3a | A sent quote has no green button; "Mark approved" is a small Secondary in a card | Conflicts with a decision | Header: Revise, Send again, View as client, Copy client link. PLT-14 Decisions: the quote page's Primary is Create job, Create invoice or Reopen job, "otherwise no Primary" (owner, 2026-11-22) | QTE-11 (question) |
| Q-3b | "Send again" shows twice on a sent quote | Still true | Header (`views/admin/quotes/show.html.erb:77-79`) and the Sent card (`_sent_panel.html.erb:13-14`) | PLT-29 |
| Q-3c | An approved quote has six white buttons and no green one; make "Schedule visit" its Primary | Conflicts with a decision | PLT-14: "Moving to another record is never Primary", and the same quote-page Decisions. Schedule visit is the job page's Primary | — |
| Q-3d | An approved quote lists the same lines three times (Jobs, Progress, Items) | Still true | `show.html.erb:164,165,173`; Q-0011 at 1280 and 360. From JOB-09 (jobs per line) and QTE-09 (progress) | QTE-11 (question) |
| Q-4a | Price per unit and discount boxes have no "$" | Still true | `views/admin/quotes/_line.html.erb:44,57`, `edit.html.erb:160`. Record a payment has one (`form_builders/shadetree_form_builder.rb:111-114`). A discount can be % or an amount | PLT-25 |
| Q-4b | Each line's move and remove buttons are icon-only | Still true (suggestion) | Screen-reader labels but no tooltip (`_line.html.erb:24-26`) | PLT-26 |
| Q-4c | "Description" is faint and doesn't look like it opens | Still true (suggestion) | A disclosure with its marker hidden, 13 px muted text (`_line.html.erb:16-17`) | PLT-26 |
| Q-5a | "How they approved" is required free text | Conflicts with a decision | `views/admin/quotes/_responses.html.erb:19`. QTE-05: "recording who did it and a required note" | — |
| Q-5b | Leaving it empty shows the browser's own "Please fill out this field." | Still true | No styled validation on staff forms; seen on Q-0002 at 1280 and 360 | PLT-27 |
| Q-5c | One-tap "by phone / in person / by email" approval choices | Still true (suggestion) | Free text with a placeholder only (`_responses.html.erb:19`) | QTE-11 (question) |
| Q-6a | A draft's preview has no way back and no Send | Partly true | It opens in a new tab (`edit.html.erb:13`). The banner's back link shows only for quotes you can't edit (`views/client_links/show.html.erb:13`); no preview has Send | PLT-30 (question) |
| Q-6b | A draft's preview leaves out Approve and Decline | Still true | They render only while waiting on the client (`views/client/quotes/_quote.html.erb:109`); a sent quote's preview shows them inert | PLT-30 |
| Q-6c | The Send page's message box cuts off its last line | Partly true | Fixed 8 rows (`views/admin/quote_sends/new.html.erb:69`): fits at 1280; at 360 the text is 207 px in a 186 px box | PLT-26 |
| Q-6d | The Send page doesn't show the email the client will get | Still true (suggestion) | Not asked for by QTE-04 | PLT-30 (question) |
| S-1a | An 8–10 am visit with 3 h of work is drawn 8 am to 1 pm, while the crew list counts 3 h | Still true | The block runs to the window's end plus the duration (`models/concerns/arrival_timing.rb:62`); the crew total adds durations (`models/schedule_view.rb:313`). JOB-03's notes chose this span, the one the overlap warnings use | JOB-14 (question) |
| S-1b | Block titles are cut off ("8–10 am Sa…") | Still true | The heading is kept to one line (`views/admin/schedule/show.html.erb:219`), the job and crew lines truncate (:220-221); 89 px blocks at 1280. The 360 agenda isn't cut | JOB-14 |
| S-2a | The red "Cancel job" sits right beside "Complete" | Partly true | 8 px apart (`views/admin/jobs/show.html.erb:35-37`), but it opens a dialog first. PLT-14 put Cancel job in the header as Destructive and kept only Archive and Delete in menus | PLT-29 (question) |
| S-2b | "Schedule visit" shows twice, in the header and the Visits card | Partly true | Only while nothing is booked (`show.html.erb:31`, `_visits.html.erb:7`). PLT-14 Decisions make it the header's Primary then | PLT-29 (question) |
| S-3a | "Completing is final" contradicts the Reopen button | Partly true | `views/admin/jobs/_complete.html.erb:10`. JOB-09 Decisions: "Completing is final" (the quantities) and "A completed job reopens only while no invoice that isn't void bills it" (owner, 2026-11-22). The words don't mention reopening | PLT-25 (question) |
| S-3b | "Ticked visits are marked done" is British wording | Still true | `_complete.html.erb:16`; "tick", "ticked" and "untick" across the app (`views/admin/jobs/_visits.html.erb:83-84`, `views/admin/quote_jobs/new.html.erb:3`) | PLT-25 (question) |
| S-4a | "Estimated hours" has no "hours" after the number | Partly true | The label says hours (`views/admin/visits/_form.html.erb:63`); the box has no suffix | PLT-25 |
| S-4b | On a phone, "Schedule visit" is at the bottom of a long form | Still true (suggestion) | 360: 1.92 screens; not sticky (`_form.html.erb:100`) | PLT-27 |
| I-1a | "Create invoice" on a completed job confirms before making a draft that can be changed | Still true (suggestion) | `views/admin/invoices/_create_with_discount.html.erb:9`. 07-payments D6 sets the confirm's wording ("a finishing invoice's confirm says progress billed earlier is taken off too"), not whether there is one | PLT-29 (question) |
| I-1b | That confirmation is titled "Are you sure?" | Still true (suggestion) | Every confirm has the same title (`views/components/_confirm_dialog.html.erb:5`) | PLT-25 |
| I-1c | New: a completed job shows "Create invoice" twice | Still true | The banner (`views/admin/jobs/show.html.erb:88`) and the Invoices card (:147), on J-0025 | PLT-29 |
| I-2a | The invoice builder says "not applied yet: $50.00" beside "Quote discount −$50.00" | Still true | `views/admin/invoices/_quote_discount.html.erb:8`, on a draft that applies all of it. The label is 07-payments D6's wording | PLT-25 (question) |
| I-2b | The invoice builder is long on a phone with no Send within reach | Still true (suggestion) | 360: 4.62 screens; Send at the top only | PLT-28 |
| I-2c | The invoice builder's price and discount boxes have no "$" | Still true | Same line partial as quotes; `_quote_discount.html.erb:10` | PLT-25 |
| I-3a | "How they paid" starts on an empty "Choose one" | Conflicts with a decision | PAY-05 Decisions: "Recording a payment has no default method: the person must choose one" (owner, 2026-11-22) | — |
| I-3b | Reference "Check #1042" shows as "Check Check #1042" | Still true | Method, then reference (`views/admin/invoices/_payments.html.erb:10`); the help text doesn't say to leave the method out | PLT-25 |
| I-3c | New: the client's receipt repeats the method the same way | Still true | `views/payment_mailer/receipt.html.erb:10`, `receipt.text.erb:5` (code only) | PLT-25 |
| I-4a | "Void" sits next to "PDF" with no guard | Partly true | Next to PDF (`views/admin/invoices/show.html.erb:16-17`), but it opens a dialog that needs a reason (`_void.html.erb:9,13`) | PLT-29 (question) |
| I-4b | The Invoices list shows Previous and Next on one page | Still true | As C-5b | PLT-26 (question) |
| I-4c | New: "Void" is a grey button while "Cancel job" is red | Still true | `views/admin/invoices/_void.html.erb:4`. PLT-14's story says anything that cancels should look dangerous; its list leaves Void out | PLT-29 (question) |
| P-1a | Settings → Business and Documents are long, with no sticky save bar | Still true (suggestion) | Business 1.99× / 2.73×, Documents 2.57× / 3.62× (1280 / 360); bar at the end (`views/admin/businesses/edit.html.erb:132-135`) | PLT-27 |
| P-1b | Business, Documents and Request form say "Save changes"; Branding says "Save branding" | Still true | `edit.html.erb:134`, `_branding_tab.html.erb:74` | PLT-25 (question) |
| P-2 | Request form has no live preview | Partly true | No preview (`views/admin/businesses/_request_form_tab.html.erb`). The page's link opens it in a new tab (:13), but only as saved | PLT-30 |
| P-3a | The email template editor puts Save first, on the left | Still true | `views/admin/message_templates/_form.html.erb:35-38`; Add client and Settings put Cancel then the Primary on the right. No recorded rule | PLT-27 (question) |
| P-3b | Built-in email templates say "Save"; your own say "Save template" | Still true | `_form.html.erb:1`, `custom_message_templates/new.html.erb:6` | PLT-25 |
| P-3c | New: four more forms put Save first, on the left | Still true | `views/admin/roles/_form.html.erb:26-29`, `automations/_form.html.erb:141-144`, `profiles/edit.html.erb:48-51`, `support_tickets/new.html.erb:23` | PLT-27 (question) |
| P-4a | Remove the Currency select; Shadetree is USD-only | Conflicts with a decision | ADR 0013: "the launch currencies are USD, CAD, GBP, EUR and AUD"; CAT-01 | — |
| P-4b | Hide or fix the Country select | Conflicts with a decision | CAT-01: "Is 'country' needed at launch? Resolved: yes, with ten supported countries" | — |
