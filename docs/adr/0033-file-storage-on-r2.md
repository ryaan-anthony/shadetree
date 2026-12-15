# 0033. Stored files on Cloudflare R2, served through the app, with a 30-day purge delay and database-only backups

- **Status:** Accepted
- **Date:** 2026-12-09
- **Specs:** PLT-09, PLT-13, BIL-01, INS-02, CLI-06, OPS-05
- **Supersedes in part:** [0023](0023-homelab-vms-and-cloudflare-tunnel.md) (files on the VM's
  disk volume, in every backup). It returns to [0008](0008-active-storage-object-storage.md)'s
  choice of S3-compatible storage, with Cloudflare R2 as the provider, and records how files are
  delivered, deleted and backed up.

## Context

Every Active Storage file (logos, request, site and visit photos, job, quote and invoice
attachments, generated PDFs, team photos, their resized copies, support ticket files and raw
support email, client import files and data export archives) lived in the Docker volume
`shadetree-<environment>_storage` on each environment's VM, and the nightly backup copied it whole.
The plans about to go on sale promise up to 50 GB (Pro) and 150 GB (Business) of photos and
attachments per business (#625), which a small VM's disk and backup mount can't hold, and a
volume ties files to one machine. The owner decided (#627, 2026-12-09): all files to Cloudflare
R2, still served through the app, nothing copied from the old volume (production has none), and
backups of the database only.

R2 keeps no old versions of an object, and files are no longer in any backup, so a file the app
deletes would be gone for good the moment it's deleted: a mistaken deletion or a bad release would
lose customers' photos.

## Options considered

1. **Keep files on the VM's disk** and grow disks and backups. Cheapest now; doesn't reach the
   promised caps, and a lost VM loses files newer than the last backup.
2. **R2 with presigned links** (the browser downloads straight from R2). Less work for the app;
   but links on R2's host outlive the app's checks (a revoked client link, a deactivated member)
   until they expire, and the owner wants every file on getshadetree.com.
3. **R2, served through the app** (Active Storage's proxy mode). Every request passes the app's
   checks; the app streams each file, using a little more of its memory and connections.
4. **Delete at once** vs **a purge delay**: with no versions and no file backups, only a delay
   makes a deletion recoverable. R2 object lifecycle can't tell a deleted file from a live one,
   so the delay is the app's.

## Decision

Staging and production store files in their own private R2 bucket (`shadetree-<env>-files`,
`infra/r2.tf`) through Active Storage's S3 service, with a token scoped to that bucket (object read
and write); development and test keep the local disk. A release without the four R2 settings
refuses to start (`StorageSettings`), so a misconfigured deploy can never write to a container's
throwaway disk, and the Deploy workflow checks them before it starts. Files are served only
through the app: proxy mode for `rails_blob_path` and the like, Active Storage's redirect routes
answer 404, pages that check access on each request redirect to a proxy URL whose signed id expires
in 5 minutes, and responses are `Cache-Control: private` so Cloudflare's cache never keeps a file
that's since been deleted or erased.

A deleted file is let go of at once (its attachment goes) and its stored copy is purged **30 days
later** (`StoragePurge`, `stored_file_purges`, the daily `PurgeStoredFilesJob`), unless it was
attached again meanwhile. Purged at once instead: a client's erasure and a business's deletion
(personal data must go when asked, so these also purge any of their files waiting out the 30 days),
generated PDFs (made again when needed) and files with their own schedule: client import files 7
days after the import finishes, data export archives when they expire, raw support email after 14
days. Those three are stored under key prefixes (`exports/`, `imports/`, `inbound-emails/`) where an
R2 lifecycle rule deletes anything after 30 days, as a safety net. Every purge is logged, without
file names.

Backups hold the database only. The nightly backup and drill, their status files and `/up/backup`
stay; the status files move to a volume of their own, mounted read-only into the app. The drill
asks R2 whether the newest 20 files the restored database names are there.

## Consequences

- Files survive a lost VM, and storage grows with the bucket, not the disk. A restore brings
  back the database; files are already in R2. A set older than 30 days can name files purged since.
- Files deleted by mistake can be attached again for 30 days (runbook, "Getting a deleted file
  back"). Until then they stay in R2 but no longer count toward the business's storage (#625
  counts attachments), and they aren't served, even by an old proxy URL (those don't expire).
- Each pending purge records its business and client, so a client's erasure also purges files
  deleted from their records in the past 30 days, deleted drafts included, and a business
  deletion purges all of its files. Purges done at once leave a row due now, so a purge that fails
  (R2 down) is retried by its job, then by the daily run, until it succeeds.
- Every download passes through Puma, so a large export or many photos use the app's
  connections; the 26 MiB body cap and the 1 GB memory cap are unchanged (downloads stream).
- Staging's records from before the move name files that stayed on the old volume: the one-off
  `bin/rails storage:forget_missing_files APPLY=1` (staging only) forgets the blobs on the old disk
  service, and refuses if any file stored since the move is missing (a wrong bucket).
- R2 tokens are made by hand in the dashboard (provider 4.x can't scope one to a bucket); the
  runbook covers creating and rotating them. Lifecycle rules are set through Cloudflare's API from
  Terraform until the provider moves to 5.x.
- Removing Shadetree's own backups once op-works backs up the databases is #628.
- **Cost:** R2's free tier covers 10 GB-month, 1M writes and 10M reads a month, then about
  $0.015/GB-month with no egress fees: $0 at launch, about $1.50 a month per 100 GB stored.

## Note (2026-12-15)

The database backups are op-works' since #628 (owner): the nightly backup, drill, status volume
and `/up/backup` named above are removed. Files are still in no backup.
