---
id: PLT-24
title: "Internationalization: Spanish, starting with the marketing site"
domain: platform
milestone: M6
depends_on: [PLT-05]
---
# PLT-24 · Internationalization: Spanish, starting with the marketing site

> Requirements: [01-platform](../../plans/01-platform.md) R30 · Issue #604

## Summary

Spanish is Shadetree's second language, in neutral Latin American Spanish. Phase 1 (this spec's
criteria) is the public marketing site and the sign-up entry, and it lays down the conventions
every later language follows. Phase 2 (the staff app, client pages, emails, PDFs and help) is
listed under Out of scope and will get its own criteria.

## User stories

- As a Spanish-speaking owner, I want to read what Shadetree does, and sign up, in Spanish.
- As a visitor whose browser prefers Spanish, I want to be offered the Spanish page, not pushed.

## Acceptance criteria

- [x] Home, Features, Pricing, About, Contact (with its sent page) and sign-up exist in Spanish at
      `/es` plus the English path (`/es/pricing`, `/es/users/sign_up`). English stays unprefixed and
      renders as before; nothing redirects by browser language, and `?locale=` is ignored.
- [x] Each of those pages says `lang="es"` or `lang="en"` and links `hreflang` en, es and
      x-default (English) where indexed; titles, descriptions and link previews (with `og:locale`)
      are in the page's language; the sitemap lists the Spanish pages.
- [x] A switch, a globe and the other language's name ("Español" or "English"), is in sight in the header of every
      marketing page, on a 360 px phone (its own row above the header) and on a desktop (in the header's row, divided
      from "Sign in" by a thin line; owner, 2026-12-11). It goes to the same page in that language (to its home page
      where a page is only in English).
- [x] English pages offer "Ver en español", floating at the bottom, when the browser's first
      language is Spanish. It can be dismissed, and the browser remembers. The English sign-in page
      links to the Spanish sign-up.
- [x] On Spanish pages, links stay in Spanish; pages only in English so far say so ("Términos
      (en inglés)"): legal pages until #274's English is final, and help until phase 2.
- [x] Signing up from `/es` saves Spanish as the person's language and as the language of the
      business they set up. From English the person has none (they follow their business) and the
      business is English. Only supported languages can be saved.
- [x] A test fails when a Spanish locale file and its English twin have different keys or
      placeholders, when a page shows a missing translation, and when Spanish has no words for an
      industry, plan feature or seeded plan.
- [x] The glossary and the low-confidence strings are listed for the fluent reviewer in
      [the translation notes](../../i18n/es-translation-notes.md).

## Conventions (every phase and language)

- **Words live in locale files**, one pair per area: `config/locales/<area>.en.yml` and
  `<area>.es.yml`, with the same keys. Views use lazy keys named after the view
  (`t(".title")` in `pricing/index` is `pricing.index.title`); helpers and controllers use full
  keys. Inside a `render layout:` block, write the full key (lazy lookup would use the layout's).
- **Words that live in data** (industries, plan features and descriptions) keep their English
  there; other languages put theirs in `marketing_data.<lang>.yml`.
- **Formats**: dates and numbers come from rails-i18n, with Latin American number style
  (1,333.12). Money stays in the business's currency.
- **Addresses**: a language other than English is a path prefix on marketing pages only.
  `/admin`, `/c/`, help, legal and sign-in take no prefix; the app and client links will follow
  saved preferences (phase 2).
- **Adding a language**: add it to `available_locales`, add `<area>.<lang>.yml` for every area that
  has a Spanish file, widen the two language checks in the database, and add its name to the
  switch. The key test then lists anything missing.

## Out of scope

- Phase 2 (#604 items 1–6, 8, 9): the staff app, client pages, emails (the contact confirmation
  and Devise emails stay English), PDFs, help articles and their screenshots, a language picker.
- Legal pages in Spanish (after #274). The static 404/500 pages, which don't use the layout.

## Implementation notes

- `LocaleFromPath` sets the language from the route's `:locale` segment; Rails reuses it for
  links in the same scope, so no `default_url_options` is needed (it would add `?locale=` to
  every other link). `LocaleHelper` lists the translated pages and builds the switch and
  hreflang. Below `xl` Spanish nav links fold into the menu (the words are longer; `xl` since
  #615's trial button). The Spanish nav's button is the short "Prueba Pro gratis" at every width,
  and trial buttons in the page may wrap onto two lines on a phone (`MarketingHelper#trial_cta_wrap`).
- #615's trial-first wording (`marketing.trial_cta.*`) is interpolated from `Billing.trial_plan`
  and `Billing.trial_days`, so a change to the trial changes both languages.
- `businesses.locale` (not null, default "en") and `users.locale` (null = follow the business),
  both checked against en and es. The staff app ignores them until phase 2, and Devise's
  "Welcome!" after sign-up is English because the next page is.
- Plan names (Free, Pro, Business; Starter is retired by #615) stay as they are in Spanish: they're product names in
  billing and the app (coordinator; needs owner confirmation). Review of #609 agrees, and asks
  that prose always say "el plan Free" / "el plan Pro"; "Gratis" can be weighed in phase 2.
- "Tú" on the marketing site (review of #609 agrees); "usted" on quotes, invoices and other
  documents clients receive is a phase 2 question.
- A page only in English (sign in, help, legal) shows the switch, whose "Español" goes to `/es`
  (coordinator; needs owner confirmation).
- "Iniciar sesión" leads to the English sign-in page without "(en inglés)" (coordinator; needs
  owner confirmation).

## Open questions

- None for phase 1. Phase 2's are in #604 (number entry, plan availability).
