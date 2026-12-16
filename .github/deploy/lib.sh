# Shared helpers for the deploy adapters. Sourced by run.sh; not run on its own.
#
# Inputs from the workflow (environment variables):
#   VARS_JSON   all GitHub variables of the repository and the job's environment, as JSON (never secrets)
#   VERSION     short commit id; the app returns it on GET /health (sites: /version.json, written by build.sh)
#   PR          pull request number (preview commands)
#   IMAGE       what `push` returned (preview_up, stage): an image reference, or for sites the folder to deploy
#   CANDIDATE, LIVE, TARGET   revision/version names from earlier steps (promote, discard, rollback, cleanup)
#   secrets     only the ones a workflow passes by name (see the workflows); empty when unused

# Note: `x=$(need NAME)` stops the script when NAME is missing, `cmd "$(need NAME)"` does not. Assign first.
die() { echo "::error::$*" >&2; exit 1; }
log() { echo "  · $*" >&2; }

# var NAME [default]: a GitHub variable (environment variables win over repository variables)
var() {
  local v j=${VARS_JSON:-}
  [ -n "$j" ] || j='{}'
  v=$(jq -r --arg k "$1" '.[$k] // empty' <<<"$j")
  printf '%s' "${v:-${2:-}}"
}
need() { local v; v=$(var "$1"); [ -n "$v" ] || die "Set the variable $1 (needed by the $(var DEPLOY_TARGET) adapter)."; printf '%s' "$v"; }

# out key value: a step output for the workflow
out() { echo "$1=$2" >> "${GITHUB_OUTPUT:-/dev/stdout}"; }

APP=$(var APP_NAME app)          # lowercase letters, digits and dashes; used in every resource name
PORT=$(var APP_PORT 8080)
PREVIEW_NAME="$APP-pr-${PR:-0}"

# The path that reports the version: /health for containers, /version.json for sites (build.sh writes it).
# An adapter may set HEALTH_CURL_ARGS, e.g. a header that lets checks past preview protection.
HEALTH_PATH=$(DEPLOY_TARGET=$(var DEPLOY_TARGET) "$(dirname "${BASH_SOURCE[0]}")/kind.sh" health-path)
HEALTH_CURL_ARGS=()

# wait_health URL [tries]: until GET URL$HEALTH_PATH contains $VERSION
wait_health() {
  local url=$1 tries=${2:-24} body i
  for i in $(seq 1 "$tries"); do
    body=$(curl -s -L --max-time 10 ${HEALTH_CURL_ARGS[@]+"${HEALTH_CURL_ARGS[@]}"} "$url$HEALTH_PATH" || true)
    if grep -q -- "$VERSION" <<<"$body"; then log "healthy: $body"; return 0; fi
    log "attempt $i: ${body:0:200}"; sleep 10
  done
  die "$url$HEALTH_PATH did not report version $VERSION."
}

# by_digest IMAGE_TAG: the pushed image as repo@sha256:…, so exactly the scanned bytes are deployed, even if someone
# pushes over the tag later. Call right after `docker push`.
by_digest() {
  local d
  d=$(docker image inspect "$1" --format '{{range .RepoDigests}}{{println .}}{{end}}' | grep -m1 "^${1%:*}@sha256:" || true)
  [ -n "$d" ] || die "No registry digest for $1 after push."
  printf '%s' "$d"
}

# Defaults; an adapter overrides them when its candidates or previews are not reachable over plain HTTPS.
cmd_check_preview()   { wait_health "${URL:?}"; }
cmd_check_candidate() { [ -n "${CANDIDATE_URL:-}" ] || die "No candidate address to check."; wait_health "$CANDIDATE_URL" 12; }
cmd_live_url()        { local u; u=$(need PRODUCTION_URL); out url "$u"; }
