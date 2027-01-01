# Operations runbook

How Shadetree runs in staging and production: set up, deploy, roll back and rotate secrets.
Database backups, their alerts and restores are op-works' job (see "Backups and restores").
It follows the owner's homelab deployment ([ADR 0023](../adr/0023-homelab-vms-and-cloudflare-tunnel.md)),
deployed with Kamal for zero downtime ([ADR 0029](../adr/0029-zero-downtime-deploys-with-kamal.md));
spec [PLT-09](../specs/platform/PLT-09-environments-deploy.md).

```
 Visitor ──HTTPS──> Cloudflare ──tunnel──> cloudflared (op-works) ──HTTPS, Origin CA cert──> VM:443
                                                                                            │
 GitHub ──> GitHub Container Registry <── image                                      kamal-proxy (:80, :443)
    │                                                                                       │ kamal Docker network
    └─> self-hosted runner (LAN) ──SSH: kamal deploy──> VM        shadetree-web-<env>-<sha> container (:3000)
                                                                     │                       │ S3 API (files)
                                                                     postgres container      Cloudflare R2 bucket
                                                                                             shadetree-<env>-files
```

Each environment is one VM with Docker. The Deploy workflow (`.github/workflows/deploy.yml`) builds
the image on a GitHub runner and pushes it to the GitHub Container Registry; then a self-hosted
runner on the LAN runs `kamal deploy` over SSH ([`config/deploy.yml`](../../config/deploy.yml)). The VM
pulls the image, starts the new container beside the old one on the `kamal` Docker network (where
the PostgreSQL container also lives), and **kamal-proxy**, which serves the Origin CA certificate
for the tunnel, switches to it once `/up` answers and drains the old one: no request is dropped.
Background jobs and recurring tasks run inside Puma (Solid Queue). Stored files (photos,
attachments, PDFs, logos, exports) are in the environment's own Cloudflare R2 bucket, served through
the app ([ADR 0033](../adr/0033-file-storage-on-r2.md), "File storage" below). op-works backs up
production's databases ("Backups and restores" below); staging's data isn't kept.

## Environments

| | Staging | Production |
| --- | --- | --- |
| Deploys | Every push to `main`, once CI and Deploy CI have passed on it | A pushed tag `vX.Y.Z` on a commit staging deployed successfully (promotion) |
| Public hostname (`APP_HOST`) | `staging.getshadetree.com` | `getshadetree.com` |
| VM, container | `stg-shadetree-vm.hostilecity.net`, `shadetree-web-staging-<sha>` | `shadetree-vm.hostilecity.net`, `shadetree-web-production-<sha>` |
| Databases | `shadetree_staging` (+ `_cache`, `_queue`, `_cable`) | `shadetree_production` (+ the same three) |
| Stored files | R2 bucket `shadetree-staging-files` | R2 bucket `shadetree-production-files` |
| Email | Real delivery, with its own SMTP credentials; staging only emails known people. Optional sandbox: `MAIL_SANDBOX=true` | Real delivery |
| Third parties | Test mode only: the deploy refuses live Stripe keys | Live keys |
| Data | Reference data the app seeds itself, plus accounts you sign up; never production data | Real |
| Backups | None: staging's data isn't kept (2026-12-12) | op-works (hostilecity/op-works, its ADR 0018) |

## One-time setup

### In op-works (per VM)

| What | Check |
| --- | --- |
| Linux with Docker; ports 80 and 443 free (kamal-proxy takes them) | `docker version`; `ss -ltn 'sport = :443 or sport = :80'` prints only the header |
| The deploy user `engineer` in the `docker` group (equivalent to root on the VM), with the runner's SSH key | from the runner: `ssh engineer@<vm> docker ps` |
| The Docker network `kamal`, created with a subnet of its own (a /24, which is `TRUSTED_PROXIES`), and the PostgreSQL container (17) joined to it, reachable there as `postgres` (or `DB_HOST`) | `docker network inspect kamal -f '{{(index .IPAM.Config 0).Subnet}}'`; `docker run --rm --network kamal postgres:17 pg_isready -h postgres` |
| The role `shadetree` (`LOGIN`), owning `shadetree_<env>`, `shadetree_<env>_cache`, `_queue` and `_cable` | `psql -U postgres -Atc "SELECT datname FROM pg_database WHERE datdba = 'shadetree'::regrole"` lists the four |
| Database backups, with alerts and a restore check (op-works, hostilecity/op-works) | op-works' own monitoring |
| The network's access control (OPNsense): ports 80 and 443 reachable from the tunnel connector, 22 from the runner (below) | from a LAN host that shouldn't reach it, `curl -k https://<vm>/up` times out |
| Swap, on a small VM (below) | `swapon --show` |

In op-works (Ansible, `remote_user: engineer`): add both VMs to the inventory
(`shadetree-vm.hostilecity.net` for production, `stg-shadetree-vm.hostilecity.net` for staging)
and to the playbook's `hosts:` line, and give each its database settings in host vars (the two
need different names and passwords), for example
`host_vars/shadetree-vm.hostilecity.net.yml`:

```yaml
postgres_app_user: shadetree
postgres_app_password: "{{ lookup('env', 'SHADETREE_PRODUCTION_DB_PASSWORD') }}"
postgres_app_databases: [shadetree_production, shadetree_production_cache, shadetree_production_queue, shadetree_production_cable]
```

and the same for staging with `shadetree_staging…` and its own password. The role needs no
`CREATEDB` and the deploy user no lingering: both were for Shadetree's own backups and restore
drills, removed in #628.

**The `kamal` network (op-works).** Kamal runs the app on a Docker network called `kamal`, so the
PostgreSQL container has to be on it too (the app reaches it as `postgres`). Create it yourself, with a subnet, before the first deploy, and join
the container:

```sh
docker network create --subnet 172.30.5.0/24 kamal   # any free private /24
docker network connect kamal postgres                # also in op-works, so it survives a rebuild
```

Set the environment's `TRUSTED_PROXIES` to that subnet: the app's only peer is kamal-proxy on this
network, which passes on the tunnel connector's `X-Forwarded-For`. Any host that can reach port 443
on the VM can send one too, so keep access to the VM's 80/443 to the tunnel connector (OPNsense).

The database needs no published port for the app: it reaches it on the `kamal` network.

**Outgoing access.** If OPNsense limits what the VMs may reach, both VMs need HTTPS (443) to these
for a deploy. The list is kept by hand in OPNsense, so change staging's and production's together:

| Host | For |
| --- | --- |
| `ghcr.io`, `pkg-containers.githubusercontent.com` | The app's image, on every deploy |
| `auth.docker.io`, `registry-1.docker.io`, `production.cloudfront.docker.com` | kamal-proxy's image from Docker Hub, on a new VM or when `config/deploy.yml` asks for a newer one |

A blocked Docker Hub host shows only when kamal-proxy changes: the deploy then fails at "Replace
kamal-proxy", as staging did on 2026-12-24 (#774). Docker sends the download itself to the third host,
and has changed that host before ([its list](https://docs.docker.com/desktop/setup/allow-list/)). Check
each VM before tagging a release that raises the version (this only downloads the image):
`docker pull basecamp/kamal-proxy:<version in config/deploy.yml>`. The running app also needs its
services: R2 (`<R2_ACCOUNT_ID>.r2.cloudflarestorage.com`), `SMTP_ADDRESS`, in production
`ANALYTICS_HOST` (Plausible, on our own network), and Stripe, Google and
Sentry where they're set up.

**Firewall.** Which hosts may reach the VM's ports 80 and 443 (the tunnel connector) and 22 (the
runner) is decided on the network, in OPNsense ([ADR 0029](../adr/0029-zero-downtime-deploys-with-kamal.md)
accepts that a LAN host that can reach port 443 could name a visitor's address, so that rule is
what keeps rate limits honest). A host rule is optional. `ufw` and similar don't see Docker's
published ports, so it would go in the `DOCKER-USER` chain, where the destination port after NAT is
kamal-proxy's own, 443 (and 80, which only redirects):

```sh
iptables -I DOCKER-USER -i ens192 -p tcp -m multiport --dport 80,443 ! -s 192.0.2.20 -j DROP
```

Docker recreates the chain when it starts, so keep such a rule with a unit that runs after Docker.

**VM size.** The VMs are small (1 vCPU, 2 GB RAM, 20 GB disk). That runs staging, but production
is better at **4 GB**: the app (Puma, Solid Queue and, for PDFs, Chrome) is capped at `APP_MEMORY`
(1 GB) next to PostgreSQL, and during a deploy the new and the old container run together for about 30 seconds, so plan for two of them (`APP_MEMORY` each) plus kamal-proxy. Add swap on each VM, which keeps a
build or a PDF spike from the out-of-memory killer:

```sh
fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab
```

The deploy checks free disk first (`MIN_FREE_MB`, 3 GB, `ops/deploy/preflight.sh`) and stops with
a message rather than fill it. Kamal keeps the last five containers and their
images and prunes the rest; `docker system df` shows what's used.

### Cloudflare

1. **Origin certificate**, per VM, created in the zone that owns the VM's hostname
   (**hostilecity.net**, not getshadetree.com: Origin CA only issues for the zone you're in): SSL/TLS →
   Origin Server → Create Certificate, key type ECC,
   hostnames: **only** the VM's internal hostname (`ORIGIN_HOST`). Copy the certificate into the
   secret `TLS_CERT` and the key into `TLS_KEY` (shown once).
2. **Tunnel public hostnames** (op-works):
   - `staging.getshadetree.com` → service **HTTPS** `https://<staging VM internal hostname>:443`
   - `getshadetree.com` → service **HTTPS** `https://<production VM internal hostname>:443`
   - Leave **No TLS Verify** off, **Origin Server Name** empty (the URL's hostname) and **HTTP
     Host Header** empty, so the app sees the public hostname. `www.getshadetree.com` is a
     Cloudflare redirect rule to the apex, not a tunnel hostname.
   - Never publish the internal hostname itself.
3. Note the tunnel connector's address as the VM sees it: it goes in `TRUSTED_PROXIES`. After the
   first deploy, check the logs' `[abuse]` lines show visitors' addresses, not the connector's.

### GitHub: the runner

- Register a **self-hosted runner for `ryaan-anthony/shadetree`** (Settings → Actions → Runners,
  repository level, default labels `self-hosted`, `Linux`, `X64`) on a LAN machine. It needs
  `bash`, `ssh`, `tar`, `openssl`, and Ruby 3.1 or newer with its headers, `gcc` and `make`, to
  install Kamal (`git` is optional). `script/ci/fetch_kamal` holds Kamal's SSH library, net-ssh, at
  `Gemfile.lock`'s version: net-ssh 8 also needs OpenSSL's headers (`libssl-dev`) on the runner, so
  install those before moving to it.
- Make it **ephemeral**: one job per registration, so nothing a job leaves behind reaches the
  next. Either `./config.sh --url https://github.com/ryaan-anthony/shadetree --token <token>
  --ephemeral` re-registered by a wrapper after each job, or a just-in-time runner
  (`POST /repos/ryaan-anthony/shadetree/actions/runners/generate-jitconfig`, then
  `./run.sh --jitconfig <config>`), started fresh, ideally in a throwaway container or VM.
- **Limit its egress** to what a deploy needs: port 22 on the two VMs, and HTTPS to GitHub
  (`github.com`, `api.github.com`, `*.actions.githubusercontent.com`,
  `codeload.github.com`, `objects.githubusercontent.com`) for the job itself. Nothing else on the LAN.
- **Fork safety:** a self-hosted runner must never run code from a fork's pull request. The
  Deploy workflow has no `pull_request` trigger: it runs only after CI and Deploy CI pass on a push
  to `main` of this repository, on tags and by hand. CI and Deploy CI run on GitHub's runners, and
  Deploy CI fails if any workflow a pull request triggers uses a self-hosted runner
  (`script/ci/check_self_hosted`). Keep Settings → Actions → "Require approval for all external
  contributors", and **never approve a fork pull request's workflow run that touches
  `.github/`**: it could add a job for the self-hosted runner.

### Before the first production deploy (required)

A tag push runs `deploy.yml` **from the tagged commit**, so whoever can push a `v*` tag could tag
a commit whose workflow skips the gate and reach the production secrets. The gate in the workflow
is only defence in depth; these settings are what protect production. **Don't create the
`production` environment's secrets until all three are in place.**

1. **A tag ruleset**: Settings → Rules → Rulesets → New ruleset → **New tag ruleset**. Name
   `release tags`, Enforcement status **Active**. Bypass list: add **Repository admin** (you).
   Target tags → Add target → **Include by pattern** `v*`. Rules: tick **Restrict creations**,
   **Restrict updates** and **Restrict deletions**. Create. Only you can then create, move or
   delete a `v*` tag.
2. **A required reviewer on `production`**: Settings → Environments → `production` → tick
   **Required reviewers**, add yourself (and tick **Prevent self-review** only if someone else
   reviews). Every production deploy then waits for your approval in the run.
3. **The deployment rule**: in the same environment, Deployment branches and tags → **Selected
   branches and tags** → Add rule → Ref type **Tag**, pattern `v*` (and no branch). A run from any
   other ref can't use the environment's secrets.

### GitHub: environments

Settings → Environments: **`staging`** (deployment branches: `main` only) and **`production`**
(set up as in the section above: tags `v*` only, with a required reviewer). Then set, in each:

| Name | Kind | Staging | Production | What it is |
| --- | --- | --- | --- | --- |
| `DEPLOY_HOST` | var | `stg-shadetree-vm.hostilecity.net` | `shadetree-vm.hostilecity.net` | The VM, as the runner reaches it |
| `DEPLOY_USER` | var | `engineer` | `engineer` | The deploy user |
| `DEPLOY_KNOWN_HOSTS` | var | `ssh-keyscan -H` lines, checked | same, **required** | The VM's SSH host keys. Unset on staging: each deploy trusts the key the VM presents (warned) |
| `DEPLOY_DIR` | var, optional | `shadetree` | `shadetree` | Working directory under the deploy user's home |
| `SSH_PRIVATE_KEY` | secret | | | The runner's key for the deploy user |
| `ORIGIN_HOST` | var, optional | (`DEPLOY_HOST`) | (`DEPLOY_HOST`) | The tunnel's origin; the certificate must cover it. Default `DEPLOY_HOST` |
| `PUBLISH_PORT`, `PUBLISH_HTTP_PORT` | vars, optional | `443`, `80` | `443`, `80` | The VM ports kamal-proxy serves HTTPS (the tunnel connects here) and the redirect on |
| `TLS_CERT`, `TLS_KEY` | secrets | | | The Origin CA certificate and key, PEM. The deploy checks it's signed by Cloudflare's Origin CA (`ops/tls/`) |
| `APP_HOST` | var | `staging.getshadetree.com` | `getshadetree.com` | Host for host authorization and links in email |
| `TRUSTED_PROXIES` | var | the `kamal` network's subnet | the same | Comma-separated IPs or CIDRs allowed to set `X-Forwarded-For`: kamal-proxy's network, e.g. `172.30.5.0/24`; none broader than /24 (IPv4) or /64 (IPv6) |
| `DB_HOST` | var, optional | `postgres` | `postgres` | The PostgreSQL container's name on the `kamal` network |
| `DB_NAME` | var, optional | `shadetree_staging` | `shadetree_production` | The primary database; the others add `_cache`, `_queue`, `_cable` |
| `DB_USER` | var, optional | `shadetree` | `shadetree` | |
| `DATABASE_PASSWORD` | secret | | | The role's password |
| `SECRET_KEY_BASE` | secret | `openssl rand -hex 64` | another one | Signs sessions and derives client-link tokens (ADR 0016) |
| `MAIL_FROM` | var | `Shadetree <no-reply@getshadetree.com>` | same | The platform sender |
| `PLATFORM_POSTAL_ADDRESS` | var | the registered address | same | Shadetree's postal address, one line, in the footer of the trial tips emails (#617): the law on marketing email requires it, so while it's unset those tips aren't sent (the rest of email is unaffected). The owner sets it once the registered address is settled (#629) |
| `SMTP_ADDRESS`, `SMTP_PORT` | vars | the provider's relay | its relay | Port default 587 (STARTTLS); nothing is sent without an address |
| `SMTP_USERNAME`, `SMTP_PASSWORD` | secrets | staging's own credentials | production's own credentials | |
| `MAIL_SANDBOX` | var, optional | unset (off) | leave unset (`true` is refused) | `true` turns on the mail sandbox: only `MAIL_ALLOWLIST` receives mail (ADR 0025) |
| `MAIL_ALLOWLIST` | var, optional | | | With the sandbox on: addresses or `@domains` that may receive mail. Include the operators' addresses, or they miss the new-business emails (OPS-02) |
| `MAIL_SANDBOX_TO` | var, optional | | | With the sandbox on: gets a copy of anything blocked |
| `SUPPORT_EMAIL` | var | `support-staging@getshadetree.com` | (unset: `support@getshadetree.com`) | The support address: contact-form mail, and the inbound address and reply-address domain (OPS-05) |
| `STRIPE_SECRET_KEY` | secret | `sk_test_…` (enforced) | `sk_live_…` | Payments (PAY, BIL specs) |
| `STRIPE_PUBLISHABLE_KEY` | var | `pk_test_…` (enforced) | `pk_live_…` | |
| `STRIPE_WEBHOOK_SECRET`, `STRIPE_CONNECT_WEBHOOK_SECRET` | secrets | test-mode endpoints' | live endpoints' | Signing secrets of the two webhook endpoints |
| `STRIPE_CONNECT_CLIENT_ID` | var | test-mode client id | live client id | Stripe Connect onboarding (PAY-03) |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | var, secret (both or neither) | staging's OAuth client | production's OAuth client | Sign in with Google (ACC-10); unset hides the button. In Google Cloud: a "Web application" OAuth client with the redirect address `https://<APP_HOST>/users/auth/google_oauth2/callback`, and a consent screen asking for email and profile only |
| `INBOUND_EMAIL_SECRET` | secret | its own value | its own value | Signs inbound support email; same value as that environment's entry in `shadetree_inbound_email_secrets` in `infra/terraform.tfvars` (OPS-05, [inbound-email.md](inbound-email.md)) |
| `EMAIL_EVENTS_SECRET` | secret | its own value | its own value | Signs late bounce and complaint reports to `/inbound/email_events`, at least 32 characters; unset turns the endpoint off (NTF-05, [email-events.md](email-events.md)) |
| `SMS_GATEWAY_URL`, `SMS_GATEWAY_FINGERPRINT`, `SMS_GATEWAY_MODEM` | vars, optional | its own router, or the shared one | its own router, or the shared one | Text messages (NTF-06, [text-messages.md](text-messages.md)); off until set, and until switched on in production's console |
| `SMS_GATEWAY_USERNAME`, `SMS_GATEWAY_PASSWORD`, `SMS_WEBHOOK_SECRET`, `SMS_ALLOWLIST` | secrets | its own values | its own values | The router's user for the app, the secret its webhook sends, and the only numbers staging texts (a secret because the deploy log is public) |
| `INBOUND_EMAIL_ENABLED` | var, optional | | | `true` turns inbound support email on once tested (OPS-05, [inbound-email.md](inbound-email.md)) |
| `STRIPE_AUTOMATIC_TAX` | var, optional | `true` (default) | `true` | `false` turns Stripe Tax off on subscriptions (needs Stripe Tax enabled in the account) |
| `TRIAL_DAYS` | var, optional | `14` (default) | `14` | Length of a new business's paid-plan trial; `0` turns trials off (BIL-05) |
| `TRIAL_PLAN` | var, optional | `pro` (default) | `pro` | The plan the trial is of |
| `BILLING_GRACE_DAYS` | var, optional | `7` (default) | `7` | Days a failed subscription payment is tolerated |
| `ANALYTICS_HOST` | var, optional | always off | where the VM reaches our Plausible, such as `http://<its internal name>:8000` | MKT-04. Unset, analytics are off. Visitors never see it: pages report to Shadetree, which passes it on. The VM needs a way through the firewall to it |
| `ANALYTICS_DOMAIN` | var, optional | always off | `getshadetree.com` (built in) | The site's name in Plausible |
| `STRUCTURED_LOGS` | var, optional | `true` (default) | `true` | JSON log lines (PLT-10) |
| `SLOW_REQUEST_MS`, `SLOW_QUERY_MS` | vars, optional | `1000`, `250` | same | PLT-10 thresholds |
| `JOB_BACKLOG_THRESHOLD`, `JOB_WAIT_THRESHOLD` | vars, optional | `100`, `600` | same | PLT-10 job alerts and `/up/jobs` |
| `JOB_FAILED_THRESHOLD`, `JOB_ALERT_REPEAT_MINUTES` | vars, optional | `1`, `60` | same | New failed jobs that raise an alert; how often each kind of job alert may repeat |
| `SENTRY_DSN` | secret, optional | the Sentry project's DSN | same DSN | Error tracking (PLT-10, ADR 0027). Unset: errors and alerts reach the log only |
| `SENTRY_ENVIRONMENT` | var, optional | (`staging`) | (`production`) | Overrides the environment name Sentry shows; default the deploy's environment |
| `JOB_CONCURRENCY` | var, optional | `1` | `1` | Solid Queue worker processes; 1 runs it inside Puma |
| `APP_MEMORY` | var, optional | `1g` | `1g` (`1536m` on a 4 GB VM) | The container's memory limit |
| `MIN_FREE_MB` | var, optional | `3072` | `3072` | Free disk a deploy needs |
| `RAILS_LOG_LEVEL` | var, optional | `info` | `info` | |
| `R2_ACCOUNT_ID` | var, **required** | the Cloudflare account ID | the same | Where the bucket is: the app uses `https://<id>.r2.cloudflarestorage.com` (ADR 0033, "File storage") |
| `R2_BUCKET` | var, **required** | `shadetree-staging-files` | `shadetree-production-files` | The environment's own bucket; the deploy refuses a name without the environment's in it |
| `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` | secrets, **required** | staging's R2 token | production's R2 token | An R2 API token with Object Read & Write on that bucket only ("File storage") |
| `SSH_LOG_LEVEL` | var, optional | `fatal` | `fatal` | `debug` while chasing an SSH or host key error in a deploy (the SSH library's log appears in Kamal's output); delete it afterwards |
| `EXTRA_SETTINGS` | var, optional | | | Any other non-secret setting, `NAME=value` per line (e.g. `FORMS_LOCKDOWN=true`, or `DB_POOL`: connections per database, 15). It can't set anything above, nor `STRIPE_*`, `PG*`, `DATABASE_*`, `TLS_*`, `SMTP_*`, `MAIL_*`, `SENTRY_*`, `INBOUND_EMAIL_*`, `R2_*` or `SECRET_KEY_BASE*` |

The deploy stops with a message when a required value is missing or malformed (the four R2
settings included: without them the app would refuse to start anyway), when a value that
must be secret is set as a variable, when staging has a live Stripe key (production with test keys
only warns), when `TRUSTED_PROXIES` is too broad, or when the certificate isn't Cloudflare's,
doesn't cover `ORIGIN_HOST`, doesn't match its key or has expired; in each case before anything
is deployed. Secrets are never printed; the values of the non-secret settings (addresses, hosts) are, in Kamal's output in the run's log, which anyone who can read the repository's Actions can read. Kamal writes the secrets to a mode-0600 env file
on the VM, `~/.kamal/apps/shadetree-<env>/env/roles/web.env`, for `docker run --env-file`; Docker
keeps them in the container's configuration, readable only by the `docker` group. The image is
pulled with the run's own short-lived token (`GITHUB_TOKEN`), and the VM is logged out of the
registry when the run ends: no registry secret is stored. The old `DB_NETWORK` variable is no
longer read (the app and PostgreSQL share `kamal`); delete it.

## Deploy

- **Staging:** merge to `main`. When CI has passed, Actions → Deploy runs, waits for Deploy CI if it
  isn't done, and deploys. One merge makes one run. If Deploy CI failed, so does the Deploy run: once
  Deploy CI passes, re-run it. Only `main`'s newest commit deploys: a run for an older one ends green
  with "Nothing was deployed" in its summary. By hand: Run workflow on `main`.
- **Production** promotes what staging runs: once staging's deploy of a commit is green (Actions →
  Deploy, or the staging environment's deployments), tag that commit:
  `git tag v1.4.0 <sha> && git push origin v1.4.0`, then approve the run. It deploys the same image
  staging ran, built once. By hand: Run workflow, "Use workflow from" the tag. A tag on a commit
  staging never deployed successfully is refused, so merge, let staging deploy, check it, then tag.
- What the workflow does, in order: a hosted job builds the image and pushes it to
  `ghcr.io/ryaan-anthony/shadetree:<sha>` (or finds it there already, as in a rollback); the
  runner checks the settings and the certificate, ships `ops/` to the VM, checks the VM
  (`ops/deploy/preflight.sh`: free disk and the `kamal` network), replaces kamal-proxy if it is
  older than `config/deploy.yml` asks for (below), then runs `kamal deploy
  --skip-push`. No backup is taken first: migrations change the schema only (AGENTS.md), and
  op-works backs up the database (#628). Kamal pulls the image,
  starts the new container (its entrypoint runs `db:prepare`, so the **migrations** run there, with
  the old release still serving), waits for `/up`, points kamal-proxy at it, drains the old one for
  30 seconds and stops it. A release that doesn't boot, migrate or answer within five minutes never
  gets traffic, and the old release keeps serving: the run fails and says why.
- **No downtime:** requests are handed to the new container once it answers, and requests in flight
  on the old one finish first. Deploy CI polls the site through a deploy and fails if one request
  is dropped. A migration that locks a table for long can still make requests wait.
- Migrations run while the old release serves, so it briefly runs against the new schema. Keep
  them backward-compatible with the previous release (add, backfill, then remove in a later
  release); rollback relies on the same rule.
- **A release that never becomes healthy** usually failed a migration: the new container's log
  (in the Deploy run's "Deploy with Kamal" step) shows the error, and the old release keeps serving.
  CI never runs migrations (it loads the schema), so a migration that only fails against real rows
  shows up here first. Fix it in a new PR (a follow-up migration, or emptying the failing one if it
  only moves data); nothing on the VM needs undoing: migrations before the failing one stay applied,
  each in its own transaction, and the old container is untouched. Example:
  `20261202100000` called today's `Job` code before `job_series` existed. Migrations now change the
  schema only, and `script/check_migrations` (CI's Lint job) fails one that uses application code.
- **Data changes that need application code** are rake tasks, not migrations: the release's PR says
  which to run once its deploy has finished, with `docker exec <container> bin/rails <task>` (the
  running `shadetree-web-<env>-…` container), as below for client search. Each is idempotent, so
  running one twice is harmless. Running them automatically after a deploy, and checking upgrades
  from what the servers run in CI, is #608 (before launch).
- **After a release that changes how client search text is built** (#494, accent-blind search, is
  one), rebuild it once the deploy has finished: `docker exec <container> bin/rails
  clients:reindex_search` (the running `shadetree-web-<env>-…` container). The migration rebuilds it
  too, but clients saved by the old release while the new one was starting keep the old form and
  aren't found by some searches until then. There is no post-deploy hook; the release's PR says
  when this is needed. Safe to run any time; it takes seconds for thousands of clients.
- **The first Kamal deploy of an environment** replaces the container the earlier deploy script
  ran (`shadetree-<env>`, which holds port 443), so it stops it, with a short outage, once. Before it: create the `kamal` network and
  join PostgreSQL to it (above), and set `TRUSTED_PROXIES` to its subnet.
- **Updating kamal-proxy** takes the site offline for a few seconds, the one deploy step that does.
  `kamal deploy` never replaces a running proxy, and fails ("too old") when Kamal needs a newer one,
  so the workflow first replaces a proxy older than `proxy.run.version` in `config/deploy.yml`. When
  a Kamal update needs a newer proxy (its release notes say), raise that version in the same PR. If
  the replacement fails, the site may be down: run the deploy again, which starts a missing proxy.
  To see the version: `docker inspect kamal-proxy --format '{{.Config.Image}}'` on the VM (`kamal
  proxy details` leaves out a stopped one, which Kamal still checks).
- A Kamal lock on the VM (`kamal lock release -d <env>`) left by a run that was killed makes the
  next deploy say so.
- The container runs as uid 1000 with a read-only file system, no capabilities, `APP_MEMORY`
  of memory and a capped log (10 MB × 5), as `servers.web.options` in `config/deploy.yml` says.
- kamal-proxy answers `404` to any host but `APP_HOST`, redirects port 80 to HTTPS, and refuses
  bodies over 26 MiB. **Its request log** (`docker logs kamal-proxy`) holds request paths, which
  include client-link tokens (ADR 0016) that the app redacts in its own log; it rotates at 10 MB
  and holds the last few days at most. Treat it as sensitive, and don't ship it anywhere.

## File storage

Every stored file (logos, request, site and visit photos, job, quote and invoice attachments,
generated PDFs, team photos, their resized copies, support ticket files and raw support email,
client import files and data export archives) is in the environment's own private Cloudflare R2
bucket, reached through R2's S3 API with a token for that bucket alone ([ADR 0033](../adr/0033-file-storage-on-r2.md)).
The app serves every file itself, on its own host, with its own checks (client links, support
tickets): no link to the bucket is ever handed out, and responses are marked private so
Cloudflare's cache never keeps one. Nothing is written to the VM's disk: the release refuses to
start without the four R2 settings, so Kamal keeps the old one serving. Development and test use
the local disk.

### Set up (once, before the release that moves to R2 deploys)

Staging won't start without these, so do them **before merging** that release; production before
its tag.

1. **Buckets:** `terraform -chdir=infra apply` creates `shadetree-staging-files` and
   `shadetree-production-files` with their lifecycle rules ([infra/README.md](../../infra/README.md),
   "File storage"). The Terraform token needs Account: Workers R2 Storage Edit.
2. **Tokens, one per environment** (dashboard): R2 → Manage R2 API Tokens → Create API token.
   Name `shadetree-<env>-app`, permission **Object Read & Write**, **Apply to specific buckets only**:
   that environment's bucket; no expiry (rotate it as below) and no IP filter (the VM's address
   isn't fixed). Copy the **Access Key ID** and **Secret Access Key** (shown once).
3. **GitHub environment** (`staging`, then `production`): variables `R2_ACCOUNT_ID` (Cloudflare
   dashboard → the account's home → Account ID) and `R2_BUCKET`; secrets `R2_ACCESS_KEY_ID` and
   `R2_SECRET_ACCESS_KEY`. Kamal passes them on (`config/deploy.yml`, `.kamal/secrets-common`).
4. Deploy, then check: upload a photo on a job and open it; open a sent quote's client link and its
   PDF; `kamal app exec -d <env> --reuse "bin/rails runner 'puts ActiveStorage::Blob.service.bucket.name'"`.

**After staging's first deploy on R2 (once):** staging's older records name files that stayed on
the old disk volume, so their pages would show broken images. List them, then forget them. Only
blobs stored on the old disk service (`local`) are forgotten (their rows go; nothing in R2 is
touched); it refuses outside staging, and refuses outright if any file stored since the move is
missing from the bucket (a wrong `R2_BUCKET`):

```sh
kamal app exec -d staging --reuse "bin/rails storage:forget_missing_files"          # how many
kamal app exec -d staging --reuse "bin/rails storage:forget_missing_files APPLY=1"  # forget them
```

The old volume `shadetree-<env>_storage` is no longer mounted; once staging runs on R2 and the task above has run, remove it on the VM: `docker volume rm shadetree-staging_storage`
(production never had files: remove it there after its first deploy). **In op-works**, remove any
backup of the `shadetree-<env>_storage` volume at the same time (#627): nothing writes to it any more.

### Deleted files: kept 30 days

A file someone deletes (a photo, an attachment, a replaced logo or team photo, a deleted record's
files) disappears from the app at once, but its stored copy stays in the bucket for 30 days, listed
in `stored_file_purges`, before the daily `PurgeStoredFilesJob` (05:55) purges it. Meanwhile it
isn't served, even to someone holding an old link to it (`StoragePurge.withheld?`). R2 keeps no old
versions and the database backups (op-works') hold the database only, so this is what makes a mistaken deletion or a bad
release recoverable. Purged at once instead: a client's erasure (with their records' files deleted
in the past 30 days), a business's deletion (with all its files waiting here), generated PDFs (made
again when needed), and files with their own schedule: client import files 7 days after the import,
data export archives when the export expires, raw support email after 14 days. Each of these also
leaves a row due at once, so a purge that fails (R2 down) is retried by its job with backoff, then
by the daily run, until it succeeds. A business deletion keeps its rows (business cleared, due now)
for the same reason. Erasure finds the client's files by client too, so files of the client's
deleted drafts go with it. Every purge is
logged: `docker logs <container> 2>&1 | grep '\[storage\]'` (file ids and sizes, never names).

**Getting a deleted file back** (within 30 days): find it, then attach it again; the daily run
keeps a file that is attached again.

```sh
kamal app exec -d production --reuse -i "bin/rails console"
StoredFilePurge.where(business_id: Business.find_by!(uid: "<uid>").id).order(created_at: :desc).limit(20).map { [ _1.blob_id, _1.record_type, _1.record_id, _1.created_at ] }
Tenancy.with_business(Business.find_by!(uid: "<uid>")) { Job.find(<record_id>).attachments.attach(ActiveStorage::Blob.find(<blob_id>)) }
```

### Storage caps and retention (#625)

Each business's photos and attachments are counted against its plan (BIL-07). The count is kept
as files come and go and counted again daily (`StorageDailyJob`, 3:10am), which also runs each
business's retention policy and the support-file policy (set in the console's Support page; each
run is in the audit log). Deletions go through the 30-day wait above, so a file the policy or a
clean-up deleted can be got back the same way within 30 days. After the release that adds caps,
count every business once so the figures show before the first daily run:

```sh
kamal app exec -d production --reuse "bin/rails storage:reconcile"
```

### Lifecycle rules

Export archives (`exports/`), client import files (`imports/`) and raw support email
(`inbound-emails/`) are stored under their own key prefix. A bucket lifecycle rule deletes anything
under them after 30 days, well after the app does, as a safety net; another aborts incomplete
uploads after a day (`infra/r2.tf`). Edit the rules in Terraform only: a change made in the
dashboard isn't noticed by `plan` and is replaced by the next apply.

### Rotating an R2 token

Create a new token for the bucket (as in step 2), set the environment's `R2_ACCESS_KEY_ID` and
`R2_SECRET_ACCESS_KEY`, re-run its last Deploy, check a photo opens, then delete the old token in
the dashboard. Do it at once if a token leaks; it can read and change every file in its bucket.

## Roll back

- **Production:** re-run the Deploy run of the last good tag (Actions → Deploy → the run → Re-run
  all jobs). Its image is in the registry, so nothing is built, and the roll-back is as gapless as
  a deploy. GitHub only re-runs runs from the last **30 days**; for an older release, push a new
  tag on that commit (`git tag v1.4.1 <good sha>`), which rebuilds it if the registry no longer holds
  its image. A tag runs the tagged commit's own `deploy.yml`, so a commit from before promotion (PR
  #578) is checked by its older gate (CI and Deploy CI passed), which may refuse it: then roll back by
  hand (below).
- **Staging:** revert on `main`. Staging always runs `main`'s newest commit.
- **By hand**, when GitHub isn't available: from a checkout with Kamal installed (`gem install kamal`
  at the version in `Gemfile.lock`), export what the Deploy workflow's job gives Kamal: the
  environment's variables and secrets under the names in the table above, plus `DEPLOY_SHA` (the
  release), `DEPLOY_HOST`, `DEPLOY_USER`, `SSH_CONFIG` (an ssh config with `Host server <DEPLOY_HOST>`),
  `REGISTRY_USERNAME`, `KAMAL_REGISTRY_PASSWORD` (a token that can read the package),
  `TLS_CERT_FILE` and `TLS_KEY_FILE` (files holding the certificate and key). Then
  check the proxy's version (above); only if it is older than `config/deploy.yml` asks for, run
  `kamal server exec -d production --version <sha> "docker pull basecamp/kamal-proxy:<version>"`, then
  `kamal proxy reboot -d production --version <sha> --confirmed` (a few seconds offline). Then
  `kamal deploy -d production --skip-push --version <sha>`. **Every setting must match the
  workflow's**: Kamal starts a new container from the release's image with exactly what you
  export (a wrong `TRUSTED_PROXIES` or `APP_HOST` changes the running site). Stop and start the app
  with `kamal app stop|start -d production`.
- **The first deploy of an environment** stops the container the earlier script ran and sets it aside
  (`shadetree-<env>-retired`). If the Kamal deploy fails, the workflow starts it again; if that fails
  too, `docker rename shadetree-<env>-retired shadetree-<env> && docker start shadetree-<env>`. After
  a success it is removed.
- The Origin CA key sits on the VM in `~/.kamal/proxy/apps-config/shadetree-<env>/tls/web/key.pem`,
  uploaded by Kamal world-readable inside `~/.kamal`, which the deploy closes to other users (0700).
- A rollback doesn't undo migrations: write a follow-up migration (or, as a last resort, have
  op-works restore the database: "Backups and restores").
- **Rolling back past #509 (usual invoice terms):** older releases only know the listed terms and
  fail on an invoice saved as `net_14` and the like. First, on the current release, run
  `kamal app exec -d production --reuse "bin/rails invoices:usual_terms_to_custom"`: those
  invoices (and their sent versions) become a chosen date, each due date kept. It also switches
  off automations whose invoice step keeps a draft to check (an older release would email those
  invoices) and lists each business and rule: tell those owners. Then roll back.
- **Rolling back past a release that changed how client search text is built** (#494): afterwards
  run `bin/rails clients:reindex_search` in the running container, so the older release's search
  finds clients saved in the newer form (accent-blind search: before it, "Núñez" wasn't found by
  "núñez" until this is run).

## Backups and restores

**Database backups, their alerts and restores are op-works' job** (hostilecity/op-works:
pgBackRest, with copies off-site, an alert when a backup is late or fails, and a periodic restore
check; owner, 2026-12-15, #628). Shadetree has no backup tooling, timer, lock or `/up/backup` of
its own any more. op-works' [ADR 0018](https://github.com/hostilecity/op-works/blob/main/docs/decisions/0018-database-backups.md)
says how its backups work, and its restore run (`ansible/restore.yml`, from the console) restores
one database into a new database beside the original, never over it. Stored files
are in R2 and aren't in the database backups (ADR 0033; deleted files are kept 30 days instead,
"File storage"). The cache and cable databases are short-lived data; the app recreates their tables.

To bring Shadetree back on a new VM or a restored database (production shown; staging is the same
with its names):

1. **Pause deploys:** Actions → Deploy → Disable workflow.
2. In op-works, bring back the VM, the `kamal` network and PostgreSQL (role and four databases),
   and restore `shadetree_production` and `shadetree_production_queue` with op-works' restore run.
   It restores into new databases beside the originals: rename them into place (or point
   `DATABASE_URL` at them) with the app stopped (`kamal app stop -d production`, or `docker stop` the running
   `shadetree-web-production-…` container) if it is running.
3. Enable the workflow and re-run the last production deploy (or start the app again with
   `kamal app start -d production`). Its migrations bring an older backup up to the release's
   schema.
4. Check sign-in, a client link and a photo. Stored files are in R2, not on the lost server, so they
   need no restoring. A backup older than 30 days can name files purged since (deleted, then purged
   30 days later): their pages show a missing image.

## Rotate a secret

1. Create the new value without revoking the old one.
2. Update it in the GitHub environment.
3. Re-run the environment's last Deploy run (or Run workflow on `main` / the tag).
4. Revoke the old value; check `/up`, sign-in and, on staging, a test email.

Special cases:

- **`SECRET_KEY_BASE`:** rotating it signs everyone out and invalidates every **client link** and
  invitation link, since their tokens are derived from it (ADR 0016). Re-issue open links
  afterwards; there's no bulk tool yet, so do it only for a leak, as an incident.
- **`DATABASE_PASSWORD`:** `ALTER ROLE shadetree PASSWORD '…'` in PostgreSQL, update the secret,
  redeploy at once (the old password stops working immediately).
- **`TLS_CERT`/`TLS_KEY`:** issue a new Origin certificate, update both secrets, redeploy, then
  revoke the old one. The deploy warns 30 days before expiry; Cloudflare sends no reminder.
- **`SSH_PRIVATE_KEY`:** add the new public key to the deploy user's `authorized_keys`, update the
  secret, deploy, then remove the old key.
- **`R2_ACCESS_KEY_ID`/`R2_SECRET_ACCESS_KEY`:** "Rotating an R2 token" under File storage.
- **Stripe, SMTP and inbound-email secrets:** roll them in the provider's dashboard (Stripe can
  keep the old webhook secret valid for a while), update, redeploy.

## Monitoring

What the app reports about itself (PLT-10). Code: `lib/observability.rb`,
`config/initializers/observability.rb`; what may and may not appear in logs:
the personal-data inventory (`docs/security/personal-data-inventory.md`, PLT-10 part 3).

### Logs

Staging and production write every log line as one JSON object to stdout (`STRUCTURED_LOGS=true`
is the production default), which Docker keeps for the container: on the VM,
`docker logs $(docker ps -qf label=destination=production -f label=service=shadetree)` (or `staging`). Lines the app didn't write itself look
like `{"time":…,"level":…,"tags":[…],"message":…}`; ours add an `event`:

| `event` | When | Fields |
| --- | --- | --- |
| `request` | Every request, including unknown paths (`warn` and `"slow":true` over `SLOW_REQUEST_MS`) | request_id, method, path (tokens, file addresses and emails blanked), controller, area, status, duration_ms, db_ms, view_ms, business_id, user_id; error_class when no controller handled it |
| `job` | Every job run (`error` if an exception escaped every retry and discard rule) | job_class, job_id, queue, duration_ms, executions, business_id, error_class, error_message (scrubbed) |
| `job_retry` / `job_discarded` | A handled failure: retry scheduled, or discarded on purpose (`warn`) | job fields, wait_seconds, error_class, error_message |
| `job_retries_exhausted` | A job ran out of retries (`error`) | job fields, error_class, error_message |
| `slow_query` | A query over `SLOW_QUERY_MS` | duration_ms, sql (no literals), source, request_id, business_id |
| `error` | Any exception reported to `Rails.error` (unhandled ones at `error`) | error_class, message (scrubbed, no database row details), location, backtrace (10 app frames), handled, source, release (`APP_REVISION`, the deployed commit), environment (`APP_ENVIRONMENT`: staging or production), request or job fields, business_id |
| `alert` | An operational problem (below), at `warn` | message, counts |

Find things: `docker logs <container> 2>&1 | grep '"event":"alert"'`, or grep for a
request id (the `X-Request-Id` response header) to get a request's line and its error. Add
`--since 1h` to narrow it. Abuse lines (`[abuse] …`: rate limits, bot checks) carry the IP
address on purpose. The health checks (`/up`, `/up/jobs`) are not logged.

**Where logs are kept.** Each container keeps Docker's `json-file` log, capped at 10 MB × 5 files
(`logging` in `config/deploy.yml`), so roughly the last 50 MB. A deploy stops the old container
but Kamal keeps the last five stopped ones, and their logs with them, so a log survives a deploy
as long as its container does: `docker ps -a --filter label=service=shadetree` lists them, and
`docker logs <name>` reads one. To search across a deploy:

```sh
for c in $(docker ps -aq --filter label=service=shadetree --filter label=destination=production); do
  docker logs "$c" 2>&1 | grep '"event":"error"'
done
```

Tuning (environment variables in the GitHub environment, all optional): `SLOW_REQUEST_MS` (1000),
`SLOW_QUERY_MS` (250), `JOB_BACKLOG_THRESHOLD` (100 jobs waiting), `JOB_WAIT_THRESHOLD` (600
seconds the oldest has waited), `JOB_FAILED_THRESHOLD` (1 new failed job), `JOB_ALERT_REPEAT_MINUTES`
(60: a backlog that lasts is alerted again at most this often). Change one and re-run the last deploy.

At `JOB_CONCURRENCY` 1 (the default) Solid Queue runs as threads inside Puma: three job threads, one
PDF at a time. Measured on 2026-12-26 (#773): 250 MB at rest, 270 MB after 1,200 pages, 570 MB at most
while printing PDFs (Chrome is about 300 MB of it). Above 1 it forks: a supervisor, dispatcher and
scheduler besides the workers. With only one worker that was 430 MB at rest and 1 GB while printing,
because a download can start a second Chrome, and each further worker adds 100 MB or more. On the 2 GB VMs keep it at 1; set `APP_MEMORY` to 2 GB or more before raising it.

If every page answers 502 for a few minutes and comes back by itself, look for the out-of-memory
killer: `dmesg -T | grep -i oom` on the VM, and `docker inspect -f '{{.RestartCount}}'` with the container's
name. (`State.OOMKilled` is no help: it's cleared when the container starts again.)

### Alerts

| Alert | Raised by | Meaning | What to do |
| --- | --- | --- | --- |
| `error` (unhandled) | A request or job failed | A bug, or a dependency down | Find the request or job id in the logs; fix, or retry the job |
| `Background jobs failed` | `JobHealthCheckJob`, every 10 minutes, at most every `JOB_ALERT_REPEAT_MINUTES` | At least `JOB_FAILED_THRESHOLD` jobs failed for good since the last alert (counted and their classes listed; each failure also arrived as its own `error`) | See "Failed jobs" below |
| `Job queue backlog over threshold` | Same, at most every `JOB_ALERT_REPEAT_MINUTES` | Too many jobs waiting, or the oldest due job has waited too long | Check Solid Queue's supervisor in the logs, then load (memory first: see `JOB_CONCURRENCY` above). PDFs run one at a time whatever it is |
| `job-health` monitor failed or missed | Sentry Cron (production's check checks in every run; staging doesn't) | Failed: a backlog (failed jobs don't fail it; database backups are op-works' and alert there, #628). Missed: the check didn't run, so workers or dispatcher are down | As above; for a missed one, `docker restart` the app container (`docker ps --filter label=destination=production`) |
| Jobs stalled | The missed `job-health` check-in above (`/up/jobs` answers 503 too; not polled yet) | The oldest due job has waited over `JOB_WAIT_THRESHOLD`: workers or dispatcher down | `docker restart` the app container; if it persists, re-run the last deploy |
| Site down | Sentry uptime monitor on production `/up` | Three checks in a row failed (no answer, or not 2xx) | Check the VM, the container (`docker ps`) and the tunnel; roll back the last deploy if it's the cause |

**Where they go:** the log, the "Background jobs" card on the operator console's home, and,
with `SENTRY_DSN` set, Sentry (ADR 0027). Every `error` and `alert` line becomes a Sentry event:
unhandled errors at `error`, handled ones and alerts at `warning`, each tagged with `business_id`
(never a name), `source`, `handled`, and `job_class` or `area`, with release (`APP_REVISION`, the
deployed commit) and environment (`SENTRY_ENVIRONMENT`, default the deploy's `staging` or
`production`). Sentry's email alerts go to the maintainer's Sentry account; nothing in the repo
names an address.

**What Sentry never gets** (`lib/observability/sentry_tracker.rb`, tested with Sentry's test
transport in `test/lib/sentry_tracker_test.rb`): no request (params, body, query string, cookies,
headers, IP), no user beyond an id, no breadcrumbs, no SQL, no job arguments, no source lines or
local variables. Context, tags and extra are masked by `config.filter_parameters` plus a wider
list (name, email, phone, address, body, notes, instructions, description, message, token, …);
exception messages lose emails, phone-like numbers, database row details and SQL literals. Free
text an exception message is built from can't be recognised, so never interpolate a client's
details into one. sentry-rails' own request, job and `Rails.error` capture is off: everything
arrives through `Observability::ErrorSubscriber`. No tracing, profiling or logs are sent.

**Set up Sentry** (once): create a free Developer account and one project (platform Rails; the
organisation's data region as you prefer), and in Project settings → Security & Privacy turn on
"Data scrubber" and "Use default scrubbers" and "Prevent storing of IP addresses" as a second layer.
Copy the DSN (Project settings → Client keys) into the `SENTRY_DSN` secret of both GitHub
environments, then re-run the last deploy of each. Never put the DSN in the code, an issue or a
chat: anyone holding it can send events and spend the month's quota (if one leaks, revoke that key
in Client keys and make a new one). To check it works, run `bin/rails sentry:test` in the app
container (`docker exec <container> bin/rails sentry:test`; the container is the running `shadetree-web-<env>-…` one): a
test ZeroDivisionError and a "Sentry test message" alert should appear in Issues, tagged with the
environment.

Sentry's own setup page suggests `stackprof`, `send_default_pii = true`, logs, the logger patch,
and tracing and profiling at 100%. We leave all of them out on purpose: they would send request
headers, IPs and log lines (client personal data, PLT-10) and spend the free plan's quotas. The
gems are `sentry-ruby` and `sentry-rails` only, and every setting lives in
`Observability::SentryTracker.configure`, not a generated `config/initializers/sentry.rb`. Staging
and production share the project and are told apart by environment.
Alerts: the default "new issue" email rule; add a rule for the
`job-health` Cron monitor (created on its first check-in) to email on failure or missed check-in.

**Free-tier limits** (Developer plan, checked 2026-11-22): 5,000 errors a month, one user,
30 days of history, one Cron monitor and one uptime monitor; email alerts included. We use errors,
the Cron monitor (`job-health`) and the uptime monitor (production `/up`); spans (5M), replays and
logs stay unused. Past the error quota Sentry drops events until the month resets (spike
protection is on by default), so keep noisy errors fixed or ignored; the log still has every
one. The app caps each error class and place at 10 events an hour per process, and each job
alert at one per `JOB_ALERT_REPEAT_MINUTES`: at most 24 a day per kind of alert, 48 for
both. If the plan allows it, also set a project rate limit (Project settings → Client keys
→ the key → Rate limiting), for example 500 an hour.

**Uptime check** (owner, 2026-11-22): Sentry's one included uptime monitor, on production `/up`.
Set it up once production answers:

1. Sentry → Monitors → Create monitor → Uptime: URL `https://getshadetree.com/up`, method `GET`,
   interval 5 minutes, the production environment. `/up` answers 200 and isn't logged, so the
   checks cost nothing and add no noise.
2. Sentry treats anything but a 2xx (after redirects) or no answer within the timeout as a
   failure, and opens an issue after 3 failures in a row (15 minutes at 5-minute checks); one
   success resolves it. Checks come from several regions in turn.
3. A monitor alone notifies nobody: add an alert (Alerts → Create alert → Uptime) for this
   monitor's downtime issues, emailing the maintainer.
4. If Cloudflare challenges the checks (Bot Fight Mode, a WAF rule), add a skip rule for path
   `/up` only.

Database backups have no uptime target here: op-works monitors them (#628); point any check that
was on `/up/backup` at op-works instead.

Later, with more monitors (Better Stack free: 10 at 3 minutes; UptimeRobot free: 50 at 5
minutes), these are ready and tested (`test/integration/uptime_check_targets_test.rb`):

| URL | Healthy | Unhealthy |
| --- | --- | --- |
| `https://<APP_HOST>/up/jobs` | 200 `ok` | 503 `stalled` |
| `https://<APP_HOST>/c/11111111111111111111111111111111` | **404** containing "We couldn't find that page" | anything else |
| staging's `/up` | 200 | anything else |

The client-link target uses a synthetic token (32 × `1`, well-formed, never issued): it runs the
client pages' routing, rate limit, link lookup and layout without a real link, whose view would
be recorded and could notify a business. Unlike the health checks, it's logged (token blanked).

### Failed jobs

Failed jobs stay in Solid Queue until retried or discarded. From a console on the VM
(`docker exec -it <container> bin/rails console`, the running `shadetree-web-production-…` container):

```ruby
SolidQueue::FailedExecution.includes(:job).last(20).map { [_1.id, _1.job.class_name, _1.error["exception_class"]] }
SolidQueue::FailedExecution.find(id).retry     # after fixing the cause
SolidQueue::FailedExecution.find(id).discard   # when it's no longer wanted
```

### Blocked client addresses

A bounce or a spam complaint blocks a client's address for that business (NTF-01, NTF-05). When
staff clear it in the app ("Send to it again" on the client's page), the mail relay may still keep
it on its own suppression list and drop the next email: remove the address there too
([email-events.md](email-events.md#the-relays-own-suppression-list)).

## The funnel

**Funnel** in the operator console (`/ops/funnel`, #614) shows what the businesses created in a
period went on to do. Choose **Last 7 days**, **Last 30 days** (the default), **Last 90 days** or
**Last 12 months**, or fill in **From (UTC)** and **To (UTC)** (dates, when filled in, are used
instead of the period), then **Show**.

- **Sign-up to paid:** businesses created → first client served (activation: a quote approved,
  a visit scheduled or an invoice sent, whichever came first) → first payment recorded (the
  business's own client paid it) → **Paid**: Shadetree's subscription had its first charge
  (Stripe's status became active). A card added during the trial isn't paid until Stripe charges
  it when the trial ends. Each percentage is of the businesses created; a business can pay
  without recording a payment, so the steps aren't nested.
- **First steps:** first quote sent, approved, visit scheduled and invoice sent, each on its own.
- **By workflow** (#618): created, served a first client and paid, split by how each business
  works now (Requests and Quotes on or off, Settings → How you work). A business that changes its
  workflow moves rows; the "First Client Served" event keeps the workflow it had then.
- **Trial outcomes:** of the businesses in the period that started a trial: paid (during the
  trial, as it ended or later), card added but not charged yet, still on their trial, moved to
  Free (trial over, never paid), and other (comped by an operator, or a first charge failing).
  Trial extensions appear with #617.

Everything is counted from the businesses' own timestamps (set once by `Funnel` when the step
happens), not from Plausible, so it's exact and covers businesses whose visitors block analytics.
Counts only: no business is named and nothing is written to the audit log.

**After the deploy that added them, run `bin/rails funnel:backfill` straight away.** It fills
each business's steps from its records (quote responses, visit and invoice events, payments,
Shadetree charges in its billing history), and moves a step set since the deploy back to when it
really first happened. It sends no events, and running it again changes nothing. Until it runs,
an older business doing something again (a visit, a payment) counts as its "first", in the
funnel and in Plausible; the backfill corrects the funnel, not Plausible, so read Plausible's
first-* events from the day after the backfill.

**Plausible events** (MKT-04), each once per business, sent with no browser or IP (so read total
conversions, not unique visitors), with properties only from `Analytics::PROPS`' fixed values:

| Event | When | Properties |
| --- | --- | --- |
| First Quote Approved | the first quote approval (by the client or recorded by staff) | none |
| First Job Scheduled | the first visit scheduled | none |
| First Client Served | activation, as above | `via`: quote_approved, visit_scheduled, invoice_sent; `workflow`: full, no_requests, no_quotes, jobs_only (#618) |
| First Payment Recorded | the first payment from a client, recorded or online | none |
| Plan Subscribed | the first charge of Shadetree's subscription | `plan`, `cycle` (monthly, yearly), `trial`: during (before or as the trial ended), after (within 14 days), none |
| Moved to Free | each move from a paid plan to Free | `reason`: trial_ended, subscription_ended, unpaid, comp_ended, other |
| Test Sent | each test quote or invoice a member sends themselves (#618), first send only | `kind`: quote, invoice |

#618: a test client (the member trying it on themselves) never sets a funnel step or sends a
"First …" event: activation is the first **real** client served, and the backfill skips test
clients too. Tries are counted by "Test Sent". The plan's clients served still counts the test
client (owner's decision).

## Monthly cost

Pre-revenue target: under **$50/month** (vision constraint). Update this table when anything
changes.

| Item | Monthly |
| --- | --- |
| Hosting: the owner's homelab VMs, PostgreSQL, runner (database backups: op-works) | $0 (owner's hardware and power) |
| Cloudflare: DNS, tunnel, Origin CA certificates (free plan) | $0 |
| Cloudflare R2: stored files, both environments (ADR 0033; the first 10 GB-month, 1M writes and 10M reads free, then $0.015/GB-month; no egress fees) | $0 at launch |
| Domain `getshadetree.com` (annual ÷ 12) | *tbd* (about $1) |
| Email: the SMTP provider (staging and production sending) | *tbd* |
| Stripe | $0 fixed; per-transaction fees |
| Analytics: self-hosted Plausible (MKT-04) | $0 if on the homelab |
| GitHub (public repository, Actions) | $0 |
| Error tracking: Sentry Developer (free; 5k errors/month, 1 Cron monitor; PLT-10, ADR 0027) | $0 |
| Uptime check: Sentry's included uptime monitor, production `/up` (PLT-10) | $0 |
| **Total** | **target < $50** |
