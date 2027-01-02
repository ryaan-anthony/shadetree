---
id: PLT-09
title: Environments, deploys & backups
domain: platform
milestone: M1
depends_on: [PLT-01, PLT-02]
---
# PLT-09 · Environments, deploys & backups

> Requirements: [01-platform](../../plans/01-platform.md) R17, R18, R20

## Summary

The deploy configuration has placeholder hosts and there is no running environment. Stand up a
staging environment that deploys automatically from `main` and a production environment that is
promoted deliberately, with backups we have actually restored.

## User stories

- As the maintainer, I want every merged PR live on staging within minutes so that I can test
  real flows (emails, links, payments in test mode).
- As the operator, I want to promote a known-good build to production with one action and roll
  back just as easily.
- As a business owner, I want my data to survive a server failure.

## Acceptance criteria

- [x] Staging and production environments exist on the hosting chosen in PLT-01, with TLS on
      their domains (op-works VMs behind the tunnel; production deploys from `v*` tags).
- [x] A merge to `main` deploys to staging automatically after CI passes.
- [x] Production deploys are triggered manually (or by tag/release) and support rollback to the
      previous release. *Tag `vX.Y.Z`; rollback re-runs an earlier deploy.*
- [x] Secrets live in the deploy platform/secret store, not in the repo; rotation is documented.
- [x] Database and uploaded files are backed up automatically (at least daily, point-in-time if
      the database choice supports it), stored off-server, retained per a documented policy.
      *Database: op-works' job since 2026-12-15 (#628): pgBackRest, off-site copies, alerting;
      its retention is set there. Files: in each environment's own Cloudflare R2 bucket, off the
      server, not in backups; a deleted file is kept 30 days before it's purged (2026-12-09, #627).*
- [x] A restore has been performed into a scratch environment and the runbook updated. *op-works
      runs a periodic restore check (2026-12-15); the app's own recovery steps in the runbook are no
      longer rehearsed by Deploy CI.*
- [x] Background job processing and scheduled tasks run in both environments.
- [x] Staging uses test-mode credentials for all third parties. *The deploy refuses live Stripe
      keys. Owner decision 2026-11-20: staging is a controlled environment that only emails
      known people, so it sends real email and the "cannot email real clients" requirement is
      dropped. The mail sandbox stays available as an option (`MAIL_SANDBOX=true` with
      `MAIL_ALLOWLIST` / `MAIL_SANDBOX_TO`), off by default.*
- [x] A deploy/runbook document covers deploy, rollback, restore (op-works'), and rotating secrets.
- [ ] Monthly infrastructure cost is recorded against the < $50 pre-revenue target. *Hosting $0;
      domain and email still to fill in.*

### Configuration the app expects

Every variable and secret, per environment, is listed in
[the runbook](../../runbooks/operations.md#github-environments). Email (NTF-01, ADR 0017):
`APP_HOST`, `MAIL_FROM`, `SMTP_ADDRESS`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD`, each
environment with its own SMTP credentials. The optional mail sandbox is `MAIL_SANDBOX`,
`MAIL_ALLOWLIST` and `MAIL_SANDBOX_TO`. Stored files (ADR 0033): `R2_ACCOUNT_ID`, `R2_BUCKET`,
`R2_ACCESS_KEY_ID` and `R2_SECRET_ACCESS_KEY`, all required: a release without them refuses to start.

## Out of scope

- Monitoring and alerting (PLT-10). Per-PR preview environments.

## Implementation notes

- The owner's fleet-cmdb pattern (ADR 0023): `.github/workflows/deploy.yml` (a hosted gate, then
  the self-hosted runner), Kamal (`config/deploy.yml`, ADR 0029) for zero-downtime deploys,
  `ops/deploy/preflight.sh` (the VM's checks), `.github/workflows/deploy-ci.yml` (image,
  deploy, zero-downtime, proxy and preflight checks: on every push to `main`, and on PRs that change
  what it checks, owner, 2027-01-01).
- kamal-proxy serves HTTPS with the Origin CA certificate and Puma plain HTTP behind it;
  forwarded headers only from `TRUSTED_PROXIES`, the `kamal` network (`lib/forwarded_headers.rb`).
- `APP_ENVIRONMENT` tells staging's errors apart.
- **Backups move to op-works** (owner, 2026-12-15, #628): `ops/backup/`, `backup.rake`,
  `RestoreCheck`, `BackupStatus`, `/up/backup`, `JobHealth`'s backup alert, the `BACKUP_*`
  settings, the status volume and the deploy's backup lock are removed. No pre-deploy backup and
  no op-works hook: migrations change the schema only (AGENTS.md).
- Files (#627, ADR 0033): Active Storage on R2 (`config/storage.yml`, `StorageSettings`), served
  through the app (proxy mode); buckets and lifecycle rules in `infra/r2.tf`, tokens by hand.
  Backups cover the database only. Deleted files wait 30 days (`StoragePurge`,
  `PurgeStoredFilesJob`), except erasure, business deletion, generated PDFs, and imports, exports
  and support email (their own schedules).

## Open questions

- ~~Hosting target?~~ Resolved by the owner (2026-11-20): their homelab VMs, set up in op-works,
  deployed the fleet-cmdb way (ADR 0023). Domains: `staging.getshadetree.com`, `getshadetree.com`.
- ~~Staging data?~~ Resolved: seeded demo data only. Production data never goes to staging.
- ~~Is a nightly backup enough, or is point-in-time recovery wanted?~~ op-works' call now
  (pgBackRest, #628).
