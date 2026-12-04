# 0033. Data changes through application code are after-deploy tasks, never migrations

- **Status:** Accepted
- **Date:** 2026-12-03
- **Specs:** PLT-09

## Context

Staging failed every deploy from 2026-12-02 to 2026-12-04. Migration `20261202100000` called
`Job.refresh_all_values!`, which runs today's `Job` code; that code reads `job_series`, which a
later migration creates. On staging, which has quote jobs, the migration raised and the new release
never became healthy. Nothing caught it before the deploy: CI loads `db/schema.rb`, and Deploy CI
migrates an empty database, where the migration did nothing.

A migration runs against the schema as it was when it was written, but any application code it
calls is whatever the release ships, possibly months later (a database that falls behind, a restore,
production catching up several releases at once: production is still on v0.1.0). Moving the
call to a later migration only works until the code changes again.

## Options considered

1. **Keep data changes in migrations, under rules** (newest when it lands, emptied once run). Needs
   people to remember a follow-up on every environment; fails silently when they don't.
2. **Rake tasks the release's PR asks the owner to run.** Easy to forget, and nothing records which
   ran where.
3. **After-deploy tasks**: files in `db/tasks`, run once each, in order, by the deploy after the
   release is serving, recorded in a table. A gem (data-migrate, maintenance_tasks) does similar;
   a small runner in the app does what's needed without a dependency or a UI.

## Decision

Migrations change the schema only, with migration helpers and SQL. A data change that needs
application code is an after-deploy task: `db/tasks/<timestamp>_<name>.rb` defining
`Tasks::<Name>#call`, idempotent and a no-op on an empty database. `bin/rails deploy_tasks:run`
runs the pending ones in version order, each in its own transaction unless it opts out, and
records each in `deploy_tasks`; a failure is recorded, reported to Sentry, stops the run and exits
non-zero. The Deploy workflow runs it in the release it just deployed (`kamal app exec --reuse
--version <sha> --primary`) once that release serves, under the backup lock. A failed task fails the
run, but the release keeps serving; re-running the run retries it.

Two checks keep it that way. `script/check_migrations` in CI's Lint job fails a migration that
refers to a constant from `app/`, `lib/` or `db/tasks` (`::Name` always counts as the app's), or uses
`.constantize`, `.const_get`, `.descendants` or `Rails.application`; this is what would have stopped
Dec 2's migration. CI's upgrade jobs then test the jumps the servers really make: each builds a
database with demo seeds using the code production runs (the newest `v*` tag) or staging runs (its
last successful deploy), migrates it and runs the tasks with the new code, and reads every model
back. An upgrade only from the PR's base would test that one PR's migrations: the base's
`db:schema:load` marks every earlier migration as run, so Dec 2's bug, which needed two PRs to
appear, would have passed. Run as staging's jump was (063915b to e8f95bc), the check fails with
Dec 2's error; v0.1.0 and 063915b to this change both pass.

## Consequences

- Application code runs against the schema it was written for: the newest one, after every
  migration.
- A data change no longer happens in the same step as the schema change. The release must work
  while its tasks haven't run yet (they run seconds later, or after a failed one is fixed), which
  the backward-compatibility rule for migrations already asks.
- Tasks stay in `db/tasks` once run (they are cheap no-ops and a record of what happened); prune
  old ones only once every environment has run them.
- New databases (`db:schema:load`, tests, a new environment) need nothing special. `db:seed` doesn't
  depend on any task.
- `20261202100000` and `20261204010000` are empty; their refresh is the task
  `20261204030000_refresh_quote_job_values`. `20261203210000` keeps its schema change; its backfill
  is `20261204030100_backfill_template_offsite_links`. Production runs both after its next tag.
- Tasks run as a second Rails process inside the serving container, within its memory limit beside
  Puma and the jobs. Tasks work in batches; one too heavy for that could run in a fresh container
  (`kamal app exec --version <sha>` without `--reuse`).
- The upgrade jobs use demo data, not real rows, so they make a failing deploy less likely, not
  impossible.
- **Cost:** none; two more CI jobs (a few minutes each).
