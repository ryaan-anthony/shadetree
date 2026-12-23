#!/usr/bin/env bash
# Brings an environment's kamal-proxy up to the version config/deploy.yml pins, before `kamal deploy`
# (PLT-09, ADR 0029). `kamal deploy` never replaces a running proxy: it fails when the proxy is older
# than Kamal supports, and leaves it alone otherwise. The Deploy workflow runs this on the runner for
# every environment, Deploy CI against its own machine, and a person deploying by hand runs it too:
#
#   proxy.sh <environment> <release sha>
#
# It needs Kamal and the settings `kamal deploy` needs (SSH_CONFIG among them). It does nothing when
# the VM has no proxy yet or its proxy is new enough. Otherwise it pulls the new image first, then
# replaces the proxy, which takes the site offline for a few seconds; the proxy keeps its routes and
# certificates, so the running release answers again without a deploy.
set -euo pipefail

if [ "$#" -ne 2 ]; then echo "usage: proxy.sh <environment> <release sha>" >&2; exit 2; fi
environment="$1" sha="$2"
[[ "$environment" =~ ^(staging|production)$ ]] || { echo "the environment must be staging or production, not '$environment'" >&2; exit 2; }
: "${SSH_CONFIG:?set SSH_CONFIG to an ssh config with a Host named server}"

fail() { echo "::error::$1" >&2; exit 1; }
is_version() { [[ "$1" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; }

# The image of the VM's proxy, or nothing when it has none. `docker inspect` sees a stopped proxy too,
# as Kamal's own check does (`kamal proxy details` lists only running ones).
proxy_image() {
  # shellcheck disable=SC2016 # expanded on the VM
  ssh -F "$SSH_CONFIG" server 'id="$(docker ps -aq --filter "name=^kamal-proxy$")" || exit 1
    [ -z "$id" ] || docker inspect kamal-proxy --format "{{.Config.Image}}"'
}

config="$(dirname "${BASH_SOURCE[0]}")/../../config/deploy.yml"
needed="$(awk '$1 == "version:" { print $2 }' "$config")"
is_version "$needed" || fail "could not read the kamal-proxy version from config/deploy.yml (proxy.run.version): '$needed'"

image="$(proxy_image)" || fail "could not read the kamal-proxy version on the VM; nothing was changed"
if [ -z "$image" ]; then echo "no kamal-proxy yet: the deploy starts $needed"; exit 0; fi
running="${image##*:}"
is_version "$running" || fail "kamal-proxy runs $image, whose version can't be read; nothing was changed. Replace it by hand: kamal proxy reboot -d $environment"
if [ "$(printf '%s\n' "$needed" "$running" | sort -V | head -n 1)" = "$needed" ]; then
  echo "kamal-proxy $running is new enough ($needed)"; exit 0
fi

# Pulled first, so the site isn't down for the download; a failed pull changes nothing.
kamal server exec -d "$environment" --version "$sha" "docker pull -q basecamp/kamal-proxy:$needed" \
  || fail "could not pull basecamp/kamal-proxy:$needed; the site is as it was"
echo "::notice::replacing kamal-proxy $running with $needed: $environment is offline for a few seconds"
if ! kamal proxy reboot -d "$environment" --version "$sha" --confirmed; then
  # It removes the old proxy before it starts the new one, so don't leave the site without either.
  echo "::warning::replacing kamal-proxy failed (above): trying to start it"
  kamal proxy boot -d "$environment" --version "$sha" \
    || fail "kamal-proxy could not be replaced (above) and $environment may be down. If the deploy lock is held, check that no other deploy is running, then: kamal lock release -d $environment. Run the deploy again: it starts a missing or stopped proxy"
fi
image="$(proxy_image)" || fail "could not read the kamal-proxy version on the VM after replacing it"
[ "${image##*:}" = "$needed" ] || fail "kamal-proxy is ${image:-missing} after replacing it, not $needed"
echo "kamal-proxy is now $needed"
