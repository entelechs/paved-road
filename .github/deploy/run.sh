#!/usr/bin/env bash
# Entry point for every deploy step: run.sh <command>. Loads the shared helpers, then the adapter named by the
# repository variable DEPLOY_TARGET (a folder next to this file), and runs cmd_<command>.
#
# The workflows only ever call these commands, so they work the same on every provider:
#   push            tag and push the locally built image `app:local`        → out: image
#   preview_up      create or update the preview of pull request $PR         → out: url
#   check_preview   wait until the preview answers with $VERSION             (default in lib.sh)
#   preview_down    delete the preview of pull request $PR
#   stage           start $IMAGE next to the live version, without traffic   → out: live, candidate, candidate_url
#   check_candidate wait until the candidate answers with $VERSION           (default in lib.sh)
#   promote         give $CANDIDATE all traffic (the previous one keeps running)
#   discard         stop $CANDIDATE after a failed check
#   rollback        give $TARGET (default: the previous version) all traffic → out: from, to
#   cleanup         stop old versions, keep $CANDIDATE (now live) and $LIVE (previous)
#   live_url        the public address of production                         → out: url
#   migrate         run the app's migrate command (apps.yml) once with the new image, before stage
# See README.md in this folder for the full contract and how to add a provider.
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
source "$HERE/lib.sh"

target=$(var DEPLOY_TARGET)
[ -n "$target" ] || die "Set the repository variable DEPLOY_TARGET (one of: $(cd "$HERE" && ls -d -- */ | tr -d / | tr '\n' ' '))."
[ -f "$HERE/$target/adapter.sh" ] || die "No adapter '$target' in .github/deploy/."
# shellcheck source=/dev/null
source "$HERE/$target/adapter.sh"

cmd=${1:?usage: run.sh <command>}
declare -F "cmd_$cmd" >/dev/null || die "Adapter '$target' has no command '$cmd'."
"cmd_$cmd"
