#!/usr/bin/env bash
# Holds the backup lock for the length of a deploy, on the environment's VM (PLT-09, ADR 0029). The
# Deploy workflow runs it over SSH around `kamal deploy`, and Deploy CI does the same:
#
#   hold.sh <environment> <sha> <database network>
#
# It takes the lock the backup, the restore drill and install.sh take (ops/backup/lock.sh): it
# refuses during a restore or after an unfinished one, and waits up to 20 minutes for a backup or
# drill (a running pg_dump would hold the migrations back). It then checks the free disk and the
# database network, prints "locked", and keeps the lock until its standard input closes (the
# deploy ended, or the SSH connection dropped), so the lock never outlives the deploy; at most
# 60 minutes. Each refusal says what to do next.
set -euo pipefail

if [ "$#" -ne 3 ]; then echo "usage: hold.sh <environment> <sha> <database network>" >&2; exit 2; fi
environment="$1" sha="$2" network="$3"
[[ "$environment" =~ ^(staging|production)$ ]] || { echo "the environment must be staging or production, not '$environment'" >&2; exit 2; }
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo "the commit must be a full SHA" >&2; exit 2; }
min_free_mb="${MIN_FREE_MB:-3072}"
[[ "$min_free_mb" =~ ^[0-9]+$ ]] || { echo "MIN_FREE_MB must be a whole number" >&2; exit 2; }
app="shadetree-$environment"
state="$HOME/.local/state/$app"

fail() { echo "deploy refused: $1. $2" >&2; exit 1; }

echo "==> wait for any backup to finish (the backup lock)"
lock_file="$state/backup.lock"
mkdir -p "$state"
exec 9>> "$lock_file"
if ! flock -n 9; then
  holder="$(cat "$lock_file" 2> /dev/null || true)"
  [[ "$holder" != restore* ]] || fail "a restore is in progress ($holder)" "Deploy again when it has finished."
  echo "waiting for: $holder"
  flock -w 1200 9 || fail "still busy after 20 minutes: $holder" "Run the workflow again later."
fi
[ ! -e "$state/restore-incomplete" ] || fail "$(cat "$state/restore-incomplete")" "Finish the restore first (docs/runbooks/operations.md)."
printf 'deploy of %s since %s, pid %s\n' "$sha" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$$" > "$lock_file"

echo "==> database network $network"
docker network inspect "$network" > /dev/null 2>&1 \
  || fail "the Docker network $network does not exist" "Create it and join the PostgreSQL container to it (docs/runbooks/operations.md, Kamal), then deploy again."

docker_root="$(docker info -f '{{.DockerRootDir}}')"
for path in "$docker_root" "$HOME"; do
  free="$(df -Pm "$path" | awk 'NR == 2 { print $4 }')"
  [ "$free" -ge "$min_free_mb" ] || fail "only ${free} MB free on $path (the deploy needs ${min_free_mb} MB)" \
    "Free some space (docker system df; docker image prune), or grow the disk, and run the workflow again."
done

echo "locked"
# Until the deploy closes this connection; a read that times out ends it too.
read -r -t 3600 _ || true
