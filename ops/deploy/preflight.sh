#!/usr/bin/env bash
# Checks the environment's VM before a deploy changes anything (PLT-09, ADR 0029). The Deploy
# workflow runs it over SSH just before `kamal deploy`, and Deploy CI does the same:
#
#   preflight.sh <environment> <database network>
#
# It checks that the database network exists and that there is enough free disk for the new image
# (MIN_FREE_MB, default 3072), then prints "ready". Each refusal says what to do next. (It replaced
# hold.sh, which also held the backup lock: database backups are op-works' job now, #628.)
set -euo pipefail

if [ "$#" -ne 2 ]; then echo "usage: preflight.sh <environment> <database network>" >&2; exit 2; fi
environment="$1" network="$2"
[[ "$environment" =~ ^(staging|production)$ ]] || { echo "the environment must be staging or production, not '$environment'" >&2; exit 2; }
min_free_mb="${MIN_FREE_MB:-3072}"
[[ "$min_free_mb" =~ ^[0-9]+$ ]] || { echo "MIN_FREE_MB must be a whole number" >&2; exit 2; }

fail() { echo "deploy refused: $1. $2" >&2; exit 1; }

echo "==> database network $network"
docker network inspect "$network" > /dev/null 2>&1 \
  || fail "the Docker network $network does not exist" "Create it and join the PostgreSQL container to it (docs/runbooks/operations.md, Kamal), then deploy again."

docker_root="$(docker info -f '{{.DockerRootDir}}')"
for path in "$docker_root" "$HOME"; do
  free="$(df -Pm "$path" | awk 'NR == 2 { print $4 }')"
  [ "$free" -ge "$min_free_mb" ] || fail "only ${free} MB free on $path (the deploy needs ${min_free_mb} MB)" \
    "Free some space (docker system df; docker image prune), or grow the disk, and run the workflow again."
done

echo "ready"
