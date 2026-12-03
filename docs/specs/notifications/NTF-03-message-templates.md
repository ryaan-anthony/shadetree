---
id: NTF-03
title: Editable message templates
domain: notifications
milestone: M5
depends_on: [NTF-01, BIL-01]
---
# NTF-03 · Editable message templates

> Requirements: [08-notifications](../../plans/08-notifications.md) R11

## Summary

Default emails are fine for launch, but businesses want to sound like themselves. Let them edit
the wording of each client-facing message, using placeholders for client and document details,
with a live preview. Automations (NTF-04) send these same templates.

## User stories

- As an owner, I want my quote email to sound like me, not like software.
- As an owner, I want to preview exactly what a client will receive before I save.
- As an owner, I want to go back to the default wording if I make a mess of it.

## Acceptance criteria

- [x] Owners/Admins can edit the subject and body text of every client-facing message in the
      message catalog. The branded layout, buttons and legal footer can't be edited.
- [x] Placeholders are offered from a documented list per message (client first name, business
      name, document number, total, due date, visit window, link). Unknown placeholders are
      flagged before saving.
- [x] A live preview renders the message with sample data, or with a real recent record when
      one is chosen.
- [x] Templates can be reset to the default. Edited templates are marked as customized.
- [x] Owners/Admins can also create additional custom templates (subject and body with
      placeholders) for use by automations and manual sends.
- [x] Text is sanitized: a template can't inject markup or scripts and can't remove the client
      link.
- [x] Editing templates is a plan feature (BIL-01). On downgrade, customized templates keep
      sending but are read-only.
- [x] Tests cover rendering, placeholder validation, sanitization, reset and tenancy.

## Out of scope

- Visual email designer, attachments in custom templates, multiple languages (backlog).

## Decisions

- **Team notifications and the test email aren't editable** (M5 planning): only the client
  emails in the catalog; the test email shows the branding as Shadetree sends it.
- **Only the subject and opening text are editable.** The summary, the button to the client's
  page, attachments and footer are fixed, so the link can't be removed and the details always
  match the document. For quote and invoice emails, the template is the note the send form
  starts with (still editable per send), since those already carry a personal message. The
  quote's or invoice's own "Message to client", if it has one, goes above it (#488).
- **`{{link}}` is offered only where the email is about one link known when it's built** (quote
  approved, payment receipt). Elsewhere the button is the link: send-form notes are written
  before the link exists, and a visit email can cover several visits.
- **A business's wording is about one visit.** An email about several visits, or a mix of
  booked, moved and cancelled, keeps the standard wording, which counts them and says what
  happened to each. A revised invoice's send form keeps the standard "updated version" note.
- **{{client_first_name}} stays the first word of a person's name** (owner, #501). A company
  (named as its company name, or ending LLC, Inc, Co.…) gets its whole name, in saved templates
  too; no name reads "Hello," (#588, option A, chosen by default after no reply, 2026-12-02).
  Wording changes reach the defaults only: saved templates keep their words (#588).

## Implementation notes

Part 1 (editing the catalog's client emails):
- `MessageTemplate` (one per business and kind) holds a subject and plain-text body; without
  one, the product's own wording is used, unchanged. `DEFINITIONS` lists each editable email
  with its default (the same words the product sends) and its placeholders; `{{name}}` is
  filled in by `MessageTemplate::Values` when the email is built. Unknown placeholders, stray
  `{{` or `}}` (#501) and HTML are refused when saving; all is escaped, a blank line a paragraph.
- Settings → Messages (`business_settings`): the list marks customized emails; the editor has
  placeholder buttons that insert at the cursor and a live preview (server-rendered as you
  type, with sample details and the business's own name), and "Go back to the default wording".
  The visit-email switches (JOB-05) sit on the same page and aren't plan-gated.
- Mailers ask `custom_subject(kind, values)`: request received, quote approved, visit booked /
  moved / cancelled (one visit) and reminder, payment receipt. Quote and invoice send forms start
  from the template's subject and note. Subjects are one line, and drop a separator (and
  brackets) an empty placeholder leaves anywhere (#501). A test sends each email with and
  without a template saved with the default wording and expects the same subject and text.
- Plan feature `message_templates`: without it the pages are read-only (with a link to plans),
  and saved templates keep sending.

Part 2 (a business's own templates, real-record previews):
- Templates of a business's own (a name, unique per business; up to 50) use the document
  placeholders (`document_number`, `document_title`, `total`, the client's and sender's names), so
  one template works for quotes and invoices. The quote and invoice send forms get "Start from":
  the usual wording, then each template filled in for that document (what's been typed is
  replaced only after asking). On a plan without the feature, saved templates still show there.
  NTF-04 will offer them for quote and invoice automations; their placeholders are about the
  document, so visit or payment automations need wording of their own there.
- "Preview" can use one of the business's ten most recent records of the right kind (quotes,
  invoices, visits or requests) instead of the samples; anything else falls back to the samples.
- #289: on a plan without editing, the page first says it's view only on Free.

## Open questions

- None.
