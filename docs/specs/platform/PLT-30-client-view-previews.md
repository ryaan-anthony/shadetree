---
id: PLT-30
title: "Previews: see what the client will see before it goes"
domain: platform
milestone: M6
depends_on: [QTE-03, QTE-04, CLI-03]
---
# PLT-30 · Previews: see what the client will see before it goes

> Requirements: [01-platform](../../plans/01-platform.md) R36

## Summary

The owner UI/UX audit of 2026-12-19 found that Branding and the email templates show a live
preview, but other client-facing things don't:
- **The request form.** Edits to its intro and link only show once saved.
- **A draft quote's preview.** It leaves out the client's Approve and Decline, and has no way
  back or on to sending.
- **The Send page.** It doesn't show the email the client will get.

Extend the preview pattern to these. Triage:
[owner audit triage](../../audits/owner-ux-audit-triage.md) (P-2, Q-6a, Q-6b, Q-6d). Mockups:
[request form](../../mockups/app/request-form-preview.html),
[draft quote preview](../../mockups/client/quote-preview.html),
[Send pages](../../mockups/app/send-preview.html).

## User stories

- As an owner, I want to see my request form as clients will while I edit it.
- As an owner, I want to check a quote exactly as the client gets it before I send it.

## Acceptance criteria

- [ ] Settings → Request form shows a preview beside the fields (below them at 360 px) that
      follows unsaved changes to the intro, and a link that opens the public page.
- [ ] A draft quote's preview shows the client's Approve and Decline, inert, as a sent quote's
      preview already does.
- [ ] A draft quote's preview has a bar, kept in view, with "Back to the quote" (the builder)
      and "Send quote" (the Send page). With no lines, Send quote is off and says why.
- [ ] The quote and invoice Send pages show the email as the client will get it (the
      business's branded email with the message, summary, button and PDF), following unsaved
      changes to To, Subject and Message. At 360 px it sits above the Send button.
- [ ] The preview never records a view, an approval or anything else as the client's.
- [ ] Empty states: a request form with no intro and a quote with no lines preview as clients
      would see them.

## Out of scope

- Previews for invoices' client pages beyond what they have today.
- A preview of texts (SMS isn't sent yet).

## Decisions

- A draft quote's preview gets a bar with "Back to the quote" and "Send quote"
  (owner, 2026-12-19).
- The quote and invoice Send pages show the email as the client will get it
  (owner, 2026-12-19).

## Open questions

- The builder opens the preview in a new tab today. With the bar's "Back to the quote", should
  it open in the same tab instead? The mockup assumes the same tab.
