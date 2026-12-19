---
id: PLT-27
title: "Forms: actions in reach, one order, and errors as you go"
domain: platform
milestone: M6
depends_on: [PLT-14, PLT-16]
---
# PLT-27 · Forms: actions in reach, one order, and errors as you go

> Requirements: [01-platform](../../plans/01-platform.md) R33

## Summary

The owner UI/UX audit of 2026-12-19 found long staff forms with their only Save at the very
end. Add client is 2 to 2.6 screens tall, Settings → Documents 2.6 to 3.6, and a visit 1.9
on a phone. Five forms put Save first on the left while the rest put Cancel then Save on the
right. A missed field shows the browser's own bubble, and a bad email says nothing until
you submit. Give staff forms one action bar that stays in reach, one order, and the kit's own
error messages. Triage: [owner audit triage](../../audits/owner-ux-audit-triage.md) (C-1, P-1a,
S-4b, P-3a, P-3c, C-2c, Q-5b). Mockup:
[`docs/mockups/app/form-actions.html`](../../mockups/app/form-actions.html).

## User stories

- As an owner on a phone, I want to save without scrolling back to the end.
- As an owner, I want to know a field is wrong as soon as I leave it.

## Acceptance criteria

- [ ] Whenever a staff form's own actions are scrolled out of view, its actions stay in view
      in a bar at the bottom, at 1280 and 360 px, and never cover the last field or the help
      text. This covers at least Add and Edit client, Settings → Business, Documents and
      Request form, and Schedule a visit.
- [ ] A short form keeps its actions where they are today.
- [ ] Every staff form and dialog puts its actions in one order and alignment, Cancel then the
      Primary on the right, including the email template, role, automation, profile and
      support forms.
- [ ] A field with a bad format (an email, say) shows the kit's error under the field when you
      leave it. An empty required field shows its error only on submit. On submit, every
      problem, including an empty required field, shows the kit's error under its field. The
      browser's own bubble never shows. Errors are announced to screen readers.
- [ ] Server-side errors still show as they do today, in the same place.
- [ ] A design-system check fails when a form's actions break the order.

## Out of scope

- The quote and invoice builders' Send (PLT-28).
- Saving automatically, or a warning when leaving with unsaved changes.

## Decisions

- One order for form actions: Cancel | Primary, right-aligned (owner, 2026-12-19).
- Show the sticky action bar whenever the form's natural submit buttons are scrolled out of
  view (owner, 2026-12-19).
- An empty required field shows its error only on submit; bad formats show on leaving the
  field (owner, 2026-12-19).
