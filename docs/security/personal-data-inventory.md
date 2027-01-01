# Personal-data inventory

> PLT-10 (R22). Where personal data lives in Shadetree, how long it stays, and what keeps it out
> of logs, monitoring and analytics. Update it in the same PR as any feature that stores,
> sends or logs personal data. Last reviewed: 2026-11-21.

**Clients** are a business's customers (no accounts). **Users** are business staff and
operators. **Visitors** use the public site and forms. A client's data belongs to the business;
erasing a client (INS-02, `ClientErasure`) removes or scrubs everything listed under Clients.

## Database (primary)

| Whose | Where (table: columns) | Kept |
| --- | --- | --- |
| Client | `clients`: display_name, company_name, notes, tags, search_text | Until erased or the business is deleted (OPS-04) |
| Client | `client_contact_methods`: value, normalized (emails, phones), label | Same |
| Member | A test client (#618, `clients.test_client`): the member's name in `display_name` and their sign-in email in `client_contact_methods`, copied when they send a test to themselves; the test documents' sends and responses hold them too, as for any client | The name and email are removed and the client archived when the member leaves the business or deletes their account (`TestClient.retire_for!`); documents already sent keep what was sent, as for any client |
| Client | `properties`: address lines, city, region, postal_code, access_notes | Same |
| Client | `client_notes.body`, `client_events.data`, `client_link_events.device` (coarse, e.g. "Phone · Safari") | Same |
| Client | `service_requests`: contact_name, contact_email, contact_phone, address, description, timing; `service_request_notes.body`; `request_follow_ups.instructions` (CLI-07, removed on erasure) | Same |
| Client | `quotes` / `invoices`: title, message, terms, internal_notes; `jobs`: title, instructions, internal_notes; `visits`: instructions, client_note; line items; `*_revisions.snapshot` | Same (financial records keep their numbers and totals after erasure) |
| Client | `visit_notes.body` (technicians' notes, can describe the client or property) | Same |
| Client | `quote_responses`: signer_name, email, message, ip_address, user_agent, signature, snapshot (the IP is evidence: in the "Quote responses" export, shown on no page) | Same; a full-export zip holding that CSV, IPs included, is deleted 7 days after it's made |
| Client | `quote_sends` / `invoice_sends`: recipient, cc; `email_messages`: to, subject, error; `payments`: reference, note, method_detail (PAY-04: card brand and last four digits, never the card number) | Same |
| Client | `text_messages`: number, body (NTF-06); `text_consents`: number, when, how and the words agreed to (NTF-07); `text_conversations`: number (NTF-08) | With the business; both go when the client is erased |
| Client / anyone | `incoming_texts`: number or sender, body (NTF-06); `text_blocks`: number (NTF-08) | With the business it's for; quarantined texts (no business) 30 days |
| Client / anyone | `text_opt_outs`: number | Kept, after erasure and with no business left, so a number that said STOP isn't texted again |
| Client | `email_suppressions.email` | Kept after erasure, so a bounced or complaining address isn't mailed again (privacy notice) |
| Client | `client_imports`: headers, examples, preview_rows, problems | Rows cleared after the 7-day undo window; abandoned uploads deleted after 2 days |
| Client | `notifications`: title, body (can name a client) | 90 days |
| Client | `automation_runs.log`, `quote_events` / `invoice_events` / `visit_events` / `service_request_events` `.data` | With the business |
| User | `users`: email, unconfirmed_email, first_name, last_name; `invitations.email`; `business_users.notification_emails` | Until the account or business is deleted |
| User | `user_sessions`: ip_address, user_agent; `audit_entries`: operator_email, ip_address, user_agent | Sessions until signed out or expired; the audit log is append-only |
| User | `data_exports.requested_by_email`; `operator_notes.body`, `support_messages.body` (may quote client details a business pasted) | With the business |
| Business | `businesses` / `locations`: email, phone, address (business contact details, often a sole trader's own) | With the business |
| User / anyone | `action_mailbox_inbound_emails`: envelope_from, envelope_to, auth_results (sender's domain and address), plus the raw message file (OPS-05 support email: whatever the sender wrote) | 14 days after processing (Action Mailbox incineration); `PurgeInboundEmailsJob` removes anything older than 14 days. By design these survive account or business deletion and client erasure for up to those 14 days |
| Business | Stripe (BIL-04) holds the billing email, address and card; Shadetree keeps only `businesses.stripe_customer_id`, `subscriptions` and `billing_events` (plan names, amounts, invoice numbers) | With the business; Stripe keeps its invoices |
| Business | `payment_accounts`: the Stripe account id and its status (no names or bank details; Stripe holds those) | With the business; deleting it disconnects the account first |
| — | `connect_events`: Stripe event id, type, account id and the few fields acted on (amounts, ids, status); no names, emails or card details, and the raw payload isn't stored or logged | 90 days |
| Visitor | `contact_messages`: name, email, business_name, body, ip_address, user_agent | IP and browser 30 days; spam 30 days; messages 2 years |

## Files (Active Storage: each environment's private Cloudflare R2 bucket, ADR 0033; local disk in development)

Visit photos, job and document attachments, request photos, stored quote and invoice PDFs and
their revisions, raw support email (`message.eml`, 14 days, see above), client import uploads (CSV, deleted 7 days after the import finishes), full data-export zips
(deleted when the 7-day link expires), support-ticket files, business logos, team photos. Files
are served only through the app, never from R2's host, and never kept by Cloudflare's cache.
A file someone deletes is kept in R2 30 days before it's purged (so a mistake can be undone);
a client's erasure and a business's deletion purge theirs at once, including any still in those
30 days. Photos are stripped of location metadata
(PLT-13). File keys are random, but `active_storage_blobs.filename` keeps the uploaded name,
which can name a client ("Smith invoice.pdf"); file addresses (signed ids, then that name) are
blanked in logs.

## Other stores

- **Queue database (Solid Queue):** job arguments are ids and global ids. Exceptions: Devise
  emails carry their one-time token, and `AnalyticsEventJob` carries a visitor's IP and browser,
  until the job finishes (finished jobs are cleared after a day; failed ones stay until retried
  or discarded). Client email jobs don't log their arguments.
  `solid_queue_failed_executions.error` keeps a failed job's raw exception message and
  backtrace, which can include database row details or an address; only operators reach it, and
  retrying or discarding the job removes it.
- **Cache and cable databases:** no personal data is written deliberately; rebuildable.
- **Backups (PLT-09, ADR 0033; op-works since 2026-12-15, #628):** the database backups are
  op-works' (hostilecity/op-works: pgBackRest, with copies off-site), not Shadetree's own; their
  schedule and retention are set there. They still hold every table above, so the data exists in
  backups until they age out. Files are not in backups. An erased client stays in older backups
  until they age out; a restore must re-run erasures done since the backup was taken.
- **Email:** outgoing email (quotes, invoices, visit notices, receipts) contains client names,
  addresses and document content and passes through the email provider (ADR 0017), named on
  the sub-processors page.
- **Incoming support email (OPS-05, ADR 0021):** passes through Cloudflare Email Routing and
  an Email Worker, which forwards a copy to the human support inbox and posts it to the app.
  The app logs only an outcome and record ids (`inbound_email.*`, `support_mail.received`),
  never addresses, subjects or bodies (`test/integration/inbound/support_emails_test.rb`).
- **Third parties:** hosting provider (everything above), Cloudflare (incoming support email), email provider, Stripe (billing
  contacts and payment details, once BIL-04/PAY online payments ship). See
  `/legal/subprocessors`. No other service receives client data; Sentry (error tracking)
  receives ids, class names and scrubbed messages only.

## Logs and monitoring

- **Request parameters** are filtered (`config/initializers/filter_parameter_logging.rb`):
  passwords, tokens, secrets, emails, phones, names, addresses (including region), notes, tags,
  search terms, and every free-text field of the public forms, quote sends and answers.
  The same list masks those attributes in `inspect` and in Rails' structured events.
- **Link tokens and file addresses** in paths (`/c/:token`, `/invitations/:token`,
  `/rails/active_storage/…`) are blanked, and email addresses in paths masked (`SecretPathLogger`,
  `Observability.path`).
- **Structured logs (production):** every line is JSON; one per request (request id, method,
  filtered path, controller, status, durations, business and user ids) and per job, retry and
  discard; no parameters and no IP address. Rails' text lines, which can quote exception
  messages, a mail server's reply or the client's IP, are switched off
  (`config/initializers/observability.rb`). The one deliberate exception: abuse lines (rate
  limits, bot checks; `AbuseProtection`) log the IP address and path (tokens blanked), to
  investigate attacks.
- **Errors and alerts** (`Observability::ErrorContext`, `ErrorSubscriber`): context is ids,
  global ids and class names only (controller and job objects are dropped); keys on the filter
  list are masked; exception messages lose Postgres' DETAIL/HINT (the failing row or key values)
  and have email addresses and phone-like numbers replaced.
  The same sanitized payload is all Sentry receives (ADR 0027, only with `SENTRY_DSN`): no
  request, cookies, headers, IP, breadcrumbs, SQL, job arguments or source lines, and a
  `before_send` scrubber masks keys and message text again (`Observability::SentryTracker`).
  Slow-query lines have literal strings removed from the SQL.
- **Tests:** `StructuredLogsTest` signs in and creates a client with distinctive details and
  fails if any of them, or a link token, reaches the log; `ObservabilityTest` checks error
  reports and slow queries the same way, and `SentryTrackerTest` the events Sentry would get.
- **Known gaps:** development logs are verbose by design (local data only). kamal-proxy's
  request log on the VMs (`docker logs kamal-proxy`, ADR 0029) holds request paths, client-link
  tokens included, which the app's own log redacts: keep it on the VM, don't ship it. Cloudflare sees request paths,
  client-link tokens included, at its edge; keep Cloudflare logging features that store full
  URLs off. An exception message the app builds from a client's free text (a name) can't be
  recognised by the scrubber: don't build one.

## Analytics (MKT-04)

Self-hosted Plausible, cookieless, on our own servers (not a third party). Verified in code
(`app/models/analytics.rb`, `app/views/layouts/marketing.html.erb`, `AnalyticsEventJob`):

- Pages report their views to Shadetree (`app/javascript/analytics.js`, `PageViewsController`), and the
  server passes them on: no browser talks to Plausible, and nothing of Plausible's runs in a page.
- Only marketing pages that opt in (`content_for :analytics`) and sign-up report, never the staff app,
  operator console, client pages (layouts `app` and `client` don't include the tag) or pages with
  tokens. The server checks again that the address is one of those pages. Only page views: no clicks,
  time on page, downloads or forms. Addresses lose their query (except campaign tags), and the page
  before is left out when it's ours, since it can be a client's private link.
- The visitor's browser and IP go along with each view, in a background job (finished ones are deleted within a day or so, and the queue is in database
  backups until those expire);
  Plausible uses them for a daily rotating hash and an approximate location, and keeps neither.
- Server-side funnel events send only an event name and a fixed, id-free URL
  (`/app/signed-up`, `/app/business-created`, `/app/first-quote-sent`) plus the visitor's
  browser and IP, which Plausible uses for a daily rotating hash and doesn't keep.
- Activation and trial-to-paid events (#614) send no browser or IP at all (they come from the
  server, a client's action or a Stripe webhook), only the event, its fixed URL and properties
  each with a fixed list of values or a pattern (`Analytics::PROPS`: via, plan, cycle, trial,
  reason), checked before the change is saved; tested in
  `test/models/funnel_test.rb`.
- No client data, user ids, business ids, emails or names are ever sent;
  `test/integration/marketing/analytics_test.rb` checks which pages report and what is sent.
