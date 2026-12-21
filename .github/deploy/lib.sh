# Shared helpers for the deploy adapters. Sourced by run.sh; not run on its own.
#
# Inputs from the workflow (environment variables):
#   VARS_JSON   all GitHub variables of the repository and the job's environment, as JSON (never secrets)
#   VERSION     short commit id; the app returns it on GET /health (sites: /version.json, written by build.sh)
#   PR          pull request number (preview commands)
#   IMAGE       what `push` returned (preview_up, stage): an image reference, or for sites the folder to deploy
#   CANDIDATE, LIVE, TARGET   revision/version names from earlier steps (promote, discard, rollback, cleanup)
#   APP_JSON    several apps in one repository (apps.yml): this app's entry (.github/deploy/apps.mjs); empty otherwise
#   MIGRATE_IMAGE  what `push` returned as migrate_image: the image for the app's migrate command (apps.yml)
#   secrets     only the ones a workflow passes by name (see the workflows); empty when unused

# Note: `x=$(need NAME)` stops the script when NAME is missing, `cmd "$(need NAME)"` does not. Assign first.
die() { echo "::error::$*" >&2; exit 1; }
log() { echo "  · $*" >&2; }

# Several apps (apps.yml): the app's name decides $APP, and every variable can be set for one app with the app's name
# in front, in capitals: SHOP_PRODUCTION_HOST wins over PRODUCTION_HOST for the app `shop`. The entry is checked
# again here, because the deploy jobs never trust what a pull request's apps.yml produced.
APP_JSON=${APP_JSON:-}
_APP_PREFIX=""
if [ -n "$APP_JSON" ]; then
  _a=$(jq -r '.name // empty' <<<"$APP_JSON")
  [[ "$_a" =~ ^[a-z][a-z0-9-]{0,29}$ ]] || die "apps.yml: the app name '$_a' must be lowercase letters, digits and dashes."
  _APP_PREFIX="$(tr 'a-z-' 'A-Z_' <<<"$_a")_"
  _p=$(jq -r '.port // empty' <<<"$APP_JSON"); [[ "$_p" =~ ^[0-9]{0,5}$ ]] || die "apps.yml: port of $_a must be a number."
  _h=$(jq -r '.health // empty' <<<"$APP_JSON"); [[ "$_h" =~ ^(/[A-Za-z0-9._~/-]*)?$ ]] || die "apps.yml: health of $_a must be a path like /health."
  _k=$(jq -r '.kind // empty' <<<"$APP_JSON"); [[ "$_k" =~ ^(container|site|source)?$ ]] || die "apps.yml: kind of $_a must be container, site or source."
  [ -z "$_h" ] || export HEALTH_PATH="$_h"
  [ -z "$_k" ] || export DEPLOY_KIND="$_k"
fi
# app_field NAME: a field of this app's apps.yml entry (empty without apps.yml)
app_field() { [ -n "$APP_JSON" ] && jq -r --arg k "$1" '.[$k] // empty' <<<"$APP_JSON" || true; }

# var NAME [default]: a GitHub variable (environment variables win over repository variables; with apps.yml, the
# app's own <APP>_NAME wins over both)
var() {
  local v j=${VARS_JSON:-}
  [ -n "$j" ] || j='{}'
  if [ -n "$_APP_PREFIX" ]; then
    v=$(jq -r --arg k "$1" --arg p "$_APP_PREFIX" '.[$p + $k] // .[$k] // empty' <<<"$j")
  else
    v=$(jq -r --arg k "$1" '.[$k] // empty' <<<"$j")
  fi
  printf '%s' "${v:-${2:-}}"
}
need() { local v; v=$(var "$1"); [ -n "$v" ] || die "Set the variable $1 (needed by the $(var DEPLOY_TARGET) adapter)."; printf '%s' "$v"; }

# out key value: a step output for the workflow
out() { echo "$1=$2" >> "${GITHUB_OUTPUT:-/dev/stdout}"; }

if [ -n "$APP_JSON" ]; then
  APP=$_a                        # the name in apps.yml
  PORT=${_p:-$(var APP_PORT 8080)}
else
  APP=$(var APP_NAME app)        # lowercase letters, digits and dashes; used in every resource name
  PORT=$(var APP_PORT 8080)
fi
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
# apps.yml `migrate`: an adapter that can reach the database runs the command once with the new image before stage
cmd_migrate()         { die "DEPLOY_TARGET=$(var DEPLOY_TARGET) cannot run the migrate command of apps.yml. Run migrations when the app starts, or use a target that supports it (vm-docker-tunnel)."; }
