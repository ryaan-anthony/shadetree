# 0029. Deploys use Kamal and kamal-proxy for zero downtime

- **Status:** Accepted
- **Date:** 2026-11-28
- **Specs:** PLT-09
- **Supersedes in part:** [0023](0023-homelab-vms-and-cloudflare-tunnel.md) (build on the VM, stop and
  swap with 30-90 s of 502s, Puma serving the Origin CA certificate). The rest of 0023 stands:
  homelab VMs, the Cloudflare tunnel, a self-hosted runner over SSH, nightly backups.

## Context

The owner asked (2026-11-28) to explore Kamal as a near drop-in for the current deploy, for
zero-downtime deploys. [0009](0009-hosting-kamal-vps.md) chose Kamal for rented VPSs; 0023 replaced
it with fleet-cmdb's pattern, which stops the container and starts the new one.

## Decision

- Deploy with Kamal 2 (`config/deploy.yml`, one destination file per environment), run on the
  self-hosted runner over SSH. kamal-proxy starts the new container beside the old one, waits for
  `/up`, switches, drains the old one, and keeps the old release when the new one never answers.
- Images are built on a GitHub-hosted runner and pushed to the GitHub Container Registry; the VM
  pulls them with the run's `GITHUB_TOKEN`, and is logged out afterwards. A rollback re-runs a
  deploy of an image already in the registry.
- kamal-proxy terminates TLS with the Cloudflare Origin CA certificate (a Kamal secret), so the
  tunnel's origin stays `https://<VM>:443`. Puma serves plain HTTP on 3000 (`lib/server_tls.rb` is gone).
- The app and PostgreSQL share a Docker network called `kamal`, which op-works creates with a
  /24 and joins the Postgres container to. `TRUSTED_PROXIES` is that subnet.
- One PR moves staging and production together (owner's decision).

## Consequences

- No dropped requests at a deploy (Deploy CI polls through one). Migrations run with the old
  release still serving, so they must stay backward-compatible for one release.
- **Accepted by the owner:** the app's only peer is kamal-proxy, so any host that can reach the
  VM's 443 could name a visitor's address in `X-Forwarded-For` and sidestep per-IP limits; OPNsense
  limits who can reach it.
- kamal-proxy's request log holds paths, including client-link tokens ([0016](0016-client-links.md)); it stays on
  the VM (runbook, personal-data inventory). Port 80 now answers, with a redirect only.
- The first Kamal deploy of each environment stops the old container and sets it aside, so it has a short outage, once; if that deploy fails the workflow starts the old container again.
- Not tried on a real VM when written: Deploy CI is the test, and may need iteration.

## Note (2026-12-15)

The nightly backups this record keeps from 0023, and the backup lock the deploy held, were
removed: op-works backs up the databases (owner, #628). The deploy now only checks the VM first
(`ops/deploy/preflight.sh`); no pre-deploy backup, since migrations change the schema only.

## Note (2026-12-23)

Kamal 2.13 needs kamal-proxy v0.10.5, for a security advisory (GHSA-4php-9m4f-pxp7), and `kamal
deploy` doesn't replace a running proxy. The deploy now replaces one older than `config/deploy.yml`
pins (`ops/deploy/proxy.sh`), so a deploy that raises the pin has a few seconds of outage; every
other deploy still has none.
