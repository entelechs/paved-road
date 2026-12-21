#!/usr/bin/env bash
# health-curl.sh <curl arguments...>: curl for checks that GitHub runs against production (release, monitor).
# When production sits behind Cloudflare Access, set the repository secrets HEALTH_ACCESS_CLIENT_ID and
# HEALTH_ACCESS_CLIENT_SECRET: a service token that an Access application on <host><health path> lets in, and
# nothing else (infra/vm-docker-tunnel/README.md). The headers go to curl through a config on stdin, never on the
# command line. Without the secrets this is plain curl.
set -euo pipefail
if [ -n "${HEALTH_ACCESS_CLIENT_ID:-}" ] && [ -n "${HEALTH_ACCESS_CLIENT_SECRET:-}" ]; then
  q() { local v=${1//\\/\\\\}; printf '%s' "${v//\"/\\\"}"; }   # escape \ and " for curl's config syntax
  printf 'header = "CF-Access-Client-Id: %s"\nheader = "CF-Access-Client-Secret: %s"\n' \
    "$(q "$HEALTH_ACCESS_CLIENT_ID")" "$(q "$HEALTH_ACCESS_CLIENT_SECRET")" | curl --config - "$@"
else
  curl "$@"
fi
