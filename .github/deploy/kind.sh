#!/usr/bin/env bash
# What the adapter in DEPLOY_TARGET deploys. <target>/kind lists what the adapter supports, the default first:
#   container  a container image the pipeline builds and scans (Azure, Cloud Run, a VM, Render, Fly.io)
#   site       a folder of static files the pipeline builds (Vercel, Cloudflare Pages)
#   source     the commit's source code; the platform builds it (Vercel for full apps: Next.js with server code)
# The variable DEPLOY_KIND picks another kind the adapter supports.
#
#   .github/deploy/kind.sh               → container | site
#   .github/deploy/kind.sh health-path   → the path the pipeline checks for the version: /health or /version.json
#   .github/deploy/kind.sh target        → DEPLOY_TARGET
# DEPLOY_TARGET comes from the environment, or from VARS_JSON. HEALTH_PATH (variable) overrides the path.
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
fromvars() { [ -n "${VARS_JSON:-}" ] && jq -r --arg k "$1" '.[$k] // empty' <<<"$VARS_JSON" || true; }
target=${DEPLOY_TARGET:-$(fromvars DEPLOY_TARGET)}
supported=container
[ -n "$target" ] && [ -f "$HERE/$target/kind" ] && supported=$(tr -s '[:space:]' ' ' < "$HERE/$target/kind" | sed 's/^ //; s/ $//')
kind=${supported%% *}
want=${DEPLOY_KIND:-$(fromvars DEPLOY_KIND)}
if [ -n "$want" ]; then
  case " $supported " in *" $want "*) kind=$want ;; *) echo "DEPLOY_KIND=$want: $target supports: $supported" >&2; exit 1 ;; esac
fi
case "${1:-kind}" in
  kind) echo "$kind" ;;
  target) echo "$target" ;;
  health-path)
    p=${HEALTH_PATH:-$(fromvars HEALTH_PATH)}
    if [ -z "$p" ]; then if [ "$kind" = site ]; then p=/version.json; else p=/health; fi; fi
    echo "$p" ;;
  *) echo "usage: kind.sh [kind|health-path|target]" >&2; exit 2 ;;
esac
