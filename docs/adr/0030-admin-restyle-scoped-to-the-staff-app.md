# 0030. Scope the admin restyle to the staff app

- **Status:** Accepted
- **Date:** 2026-11-30
- **Specs:** PLT-23

## Context

PLT-23 restyles the staff admin: a light sidebar, an inset content frame, ringed cards, figure
strips and dense rows. The kit's classes (`.card`, `.btn`, `.banner`, `.tabs`, `.menu` and the
rest) are shared: the operator console, the marketing site and the client pages use them too, and
PLT-23 requires those surfaces to stay exactly as they are. In the staff app, the toasts, the
confirm dialog, the guided tour and the skip link render outside the shell's wrapper, beside it.

## Options considered

1. **Restyle the kit classes in place.** One set of rules. But every surface changes at once, and
   the console, marketing and client pages would need overrides to look as they do today.
2. **New class names for the restyled kit** (`.card-v2`). The other surfaces are untouched, but
   every staff view changes markup, doubling the diff and the kit.
3. **Scope the restyled rules to the staff app.** The `app` layout's `<body>` carries a `staff`
   class, and the restyle's rules are written under it. Markup and class names stay the same.

## Decision

Option 3. The restyle's rules in `components.css` sit under `.staff`, in a section of their own
inside `@layer components`. Only the `app` layout's `<body>` has the class, so it reaches the shell,
the toasts, the confirm dialog and the tour. The style guide is wrapped in a `.staff` element, so it
shows the kit as the staff app has it (the client pages' brand button keeps its own look). Everything outside keeps today's rules.

## Consequences

- The operator console, marketing site and client pages can't change by accident; a test compares
  their markup and stylesheet classes before and after. The account and legal-acceptance pages use
  the `application` layout, so they keep today's look too (PLT-23, out of scope).
- The rules never leave `@layer components`, so Tailwind utilities still win over them. Every
  modifier and state of a restyled class is scoped as well, so a scoped base rule (`.staff .btn`)
  can't override an unscoped modifier (`.btn-sm`).
- New values are new theme tokens; no existing colour token changes value, since the console and
  the marketing site use the sidebar's dark tokens. A token only the staff shell uses (the
  sidebar's width) may change.
- The kit's contrast and style-guide tests, which read rules by their selector, are extended to read
  the scoped rules too.
- Two looks live in one stylesheet until the other surfaces are restyled; a later spec that
  restyles them can lift the rules out of `.staff` and drop the old ones.
- **Cost:** none.
