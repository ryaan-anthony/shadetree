# Agent guide

Shadetree is a low-cost quoting, scheduling and invoicing platform for small service businesses
(Rails 8.1, server-rendered, Hotwire). This is the short version of
[`CONTRIBUTING.md`](CONTRIBUTING.md) for coding agents. Read both before your first PR.

## Where things are

- `docs/plans/`: requirements per domain (the why and what). Start with `00-vision.md`.
- `docs/specs/<domain>/`: one spec per deliverable feature, with acceptance criteria.
- `docs/mockups/`: clickable HTML screens per spec. This is design direction, not code to copy.
- `docs/adr/`: architecture decision records. Follow them; propose a new ADR to change one.
- `docs/audits/`: triage of outside reports (QA, UX, security). [How to triage one](docs/audits/README.md):
  reports become specs, never issues directly.
- GitHub Issues: one per spec (`[ID] Title`), with labels, milestones and "blocked by" links.
- `.project/`: the original 2025 plan. **Superseded**; ignore it unless asked.

## Workflow

1. Work on one issue whose blockers are closed. Read its spec and plan first.
2. Resolve **(blocking)** open questions in the issue before coding. Don't guess.
3. You make the implementation decisions; specs contain none. Record significant or
   hard-to-reverse decisions as an ADR.
4. Branch `<spec-id>-<slug>` (for example `qte-01-quote-builder`) from `main`.
5. Keep PRs small (under ~400 changed lines). Link the issue with `Part of #N` or `Closes #N`,
   and tick the acceptance criteria you satisfy.
6. Update the spec in the same PR if scope changes or a question gets answered, then run
   `script/plan/lint`.
7. Every code PR gets an [independent review](#independent-review) before it merges, and its
   findings are addressed in the PR.

## Independent review

A separate agent that didn't write the change reviews it. Give it the PR number and the owner's
decisions for the change, word for word where possible. It starts from the PR body, the diff and
those decisions, not from the author's reasoning, and checks:

- **Correctness:** every caller of what changed, edge cases, races and retries. What breaks, and how.
- **Security:** authorization, tenant scoping, input handling, secrets, CSP, data sent to outside services.
- **Scope:** exactly what was decided, no more and no less. A product choice the owner didn't make
  is a question for the owner, not a fix.
- **Tests:** they cover the new behavior and the edge cases found, and would pass (read the fakes
  and fixtures).
- **Conventions:** this guide and the specs first, then general best practice.

It doesn't push changes, checks each claim against the source, and says what it couldn't verify
(tests it couldn't run, say). It posts **one** combined PR comment, sorted into **Must fix**,
**Should fix or decide** and **Minor**, each with file:line and a suggested fix, plus a short note
of what it checked and found fine.

## Money checks

Run these after any major change to how something is priced, billed, credited or paid. They're too
slow for every PR, so they have their own workflow, **Money checks**
([money.yml](.github/workflows/money.yml)): it starts by itself on a PR that touches the money code,
runs nightly on `main`, and can be started from the Actions tab (`gh workflow run money.yml --ref <branch>`).

- **Scenarios:** 2,500 random walks from request to last payment (`money_flow_test.rb`) and 2,500 of
  progress billing (`progress_billing_test.rb`), with a new seed each run. A failure prints the line
  that replays it. Fix the cause, and add that case as an ordinary test.
- **Mutations:** `script/money/mutate` breaks the code in each known way
  (`script/money/mutations.rb`) and fails if the tests don't notice. New money rule: add the change
  that would break it. A mutation reported stale: update it to the new code.

CI's Tests job runs the same scenarios with a fixed seed, only a few of them.

## Non-negotiables

See `docs/plans/00-vision.md` → Cross-cutting requirements.

- **Tenancy:** a business's data is never visible to another business. Business-owned models
  `include BusinessOwned` (needs `business_id` and `uid`), form-settable associations use
  `belongs_to_business_record`, and every data feature has a test using
  `assert_not_found_across_businesses`. `Tenancy.across_businesses(reason:)` is the only bypass
  and needs a reviewer's eye ([ADR 0014](docs/adr/0014-tenant-scoping-enforcement.md)).
- **Roles:** Owner, Admin and Technician, enforced server-side and tested.
- **Clients** (a business's customers) never have accounts; they act through secure client links:
  `ClientLink.issue!(document, actions:)`, controllers `include ClientLinkAccess`, one-time
  actions go through `client_link_action!` ([ADR 0016](docs/adr/0016-client-links.md)).
- **Money and time:** money is exact (never floats); times are stored in UTC and shown in the
  business's time zone. Use `Money`, `money :price` (`HasMoney`), `Pricing::DocumentTotals`,
  `business.today`, `business.local_time`, `local_time`/`money` helpers, `ClientLink` (client-facing URLs, ADR 0016) and
  `business.next_document_number` ([ADR 0013](docs/adr/0013-money-time-and-numbering.md)).
- **Mobile:** every page works at 360 px wide.
- **Secrets and data:** no secrets, client personal data or production data in code, logs,
  fixtures, screenshots or PRs.
- **CI:** lint, security scans, unit/integration and system tests must be green.
- **Migrations change the schema only,** with migration helpers and plain SQL: never application
  models, services, constants, callbacks or `Rails.application` (a throwaway model defined inside
  the migration is allowed, SQL is better). A migration runs today's code against the schema as it
  was when it was written, so app code in one breaks once that code reads a newer table (staging
  could not deploy from 2026-12-02 to 2026-12-04 because of this). A data change that needs
  application code is a rake task, idempotent, that the PR asks to run after deploy (like
  `clients:reindex_search`). `script/check_migrations` (CI's Lint job) enforces this; automated
  after-deploy tasks and an upgrade check in CI are #608, before launch.

## Sending to clients

Any action that emails or texts a client adds `before_action :require_confirmed_sender`, and
background sends check `user.can_send_to_clients?`. Unconfirmed users can do everything else.

## Building UI

- Use the kit before writing new markup: browse `/styleguide` in development. Classes live in
  `app/assets/tailwind/components.css`, partials in `app/views/components`, helpers in
  `ComponentsHelper` (`button_classes`, `badge`, `card`, `empty_state`, `page_header`, `modal`,
  `pagination`), `ControlsHelper` (`tabs`, `segmented_control`, `menu`) and `IconsHelper` (`icon "calendar"`, Feather names).
- Forms use the default builder's `f.field`, `f.check` and `f.submit_button`: labels, help,
  errors and ARIA come for free.
- Colours, radii and shadows come from `app/assets/tailwind/theme.css` tokens (`text-muted`,
  `bg-canopy`, `rounded-card`). Don't hard-code hex values or add a CDN.
- Pick the layout by audience: `app` (staff, under `Admin::`), `client` (business-branded, no
  staff chrome) or `marketing` (public). Confirmations use `data-turbo-confirm`, flashes render
  as toasts, behaviour goes in a Stimulus controller, not an inline `<script>`.
- `bin/dev` runs the Tailwind watcher; CI and the Docker build compile the CSS.

## Help articles

Write or update the help article with each feature (OPS-06). Articles are Markdown in
`content/help/articles/<slug>.md` (front matter: see `HelpCentre`), in plain words with the app's
exact button labels, one action per step, each with a picture. Pages link to theirs with
`learn_more(:topic)`; declare new topics in `content/help/topics.yml`. Declare each screenshot in
the article's front matter and run `bin/help-screenshots` (or label the PR "help screenshots"):
CI fails when a screen in one has changed since its capture, and the article must then be re-read
and its `reviewed` date updated: see [the help screenshots runbook](docs/runbooks/help-screenshots.md).
The check compares each screen's HTML, so a change only to CSS isn't noticed: after a restyle,
retake every picture with `bin/help-screenshots --all`.

## Commands

| Task | Command |
| --- | --- |
| Set up (idempotent) | `bin/setup --skip-server` |
| Run the app | `bin/dev`; sign in as `owner@example.com` / `shadetree-demo-1` |
| Tests | `bin/rails test`, `bin/rails test:system` |
| Lint | `bin/rubocop` (`-a` to auto-fix) |
| Security | `bin/brakeman`, `bin/bundler-audit`, `bin/importmap audit` |
| Migration lint | `script/check_migrations` |
| Plan docs | `script/plan/lint`; `script/plan/sync_issues --dry-run` after editing specs |
| Help screenshots | `bin/help-screenshots` (capture changed and new), `--check` (what CI runs); [runbook](docs/runbooks/help-screenshots.md) |

Add demo data for new records to `db/seeds/development.rb`.

## Changing the plan

Edit specs or plans in a PR. After merge, `script/plan/sync_issues` updates the issues. Don't
edit generated issue bodies by hand; discussion belongs in issue comments.
