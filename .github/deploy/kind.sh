#!/usr/bin/env bash
# What the adapter in DEPLOY_TARGET deploys, read from <target>/kind next to this file:
#   container  a container image (the default; Azure Container Apps, Cloud Run, a VM)
#   site       a folder of static files (Vercel, Cloudflare Pages)
#
#   .github/deploy/kind.sh               → container | site
#   .github/deploy/kind.sh health-path   → the path the pipeline checks for the version: /health or /version.json
# DEPLOY_TARGET comes from the environment, or from VARS_JSON. HEALTH_PATH (variable) overrides the path.
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
fromvars() { [ -n "${VARS_JSON:-}" ] && jq -r --arg k "$1" '.[$k] // empty' <<<"$VARS_JSON" || true; }
target=${DEPLOY_TARGET:-$(fromvars DEPLOY_TARGET)}
kind=container
[ -n "$target" ] && [ -f "$HERE/$target/kind" ] && kind=$(tr -d '[:space:]' < "$HERE/$target/kind")
case "${1:-kind}" in
  kind) echo "$kind" ;;
  health-path)
    p=${HEALTH_PATH:-$(fromvars HEALTH_PATH)}
    [ -n "$p" ] || { [ "$kind" = site ] && p=/version.json || p=/health; }
    echo "$p" ;;
  *) echo "usage: kind.sh [kind|health-path]" >&2; exit 2 ;;
esac
