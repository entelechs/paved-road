# Fly.io, for apps in a container (kind: container). The pipeline builds and scans the image and pushes it to Fly's
# registry. Fly runs exactly that image, by digest.
#   release    `fly deploy --strategy bluegreen`: new machines start next to the old ones and get traffic only after
#              their health check on /health passes. The pipeline checks again right after, and rolls back if needed.
#   rollback   deploy the previous release's image again (Fly keeps the images)
#   previews   one Fly app per pull request, <app>-pr-<n>, removed when the PR closes (public: Fly has no sign-in in
#              front of it; set PREVIEW_PUBLIC=true, or PREVIEWS=off for apps that must stay private before release)
# The Fly configuration is generated here from variables, so there is no fly.toml to keep in step.
# Variables: FLY_APP (default: the app name), FLY_ORG (default personal), FLY_REGION (default ams), APP_PORT.
# Secrets: DEPLOY_TOKEN (a Fly deploy token: `fly tokens create deploy`; previews need an org token).
# App settings and secrets live in Fly (`fly secrets set`), not in GitHub. Set-up: infra/fly/README.md.

FLYCTL_IMAGE=flyio/flyctl:v0.5.35@sha256:287feaeb82232400cd1d57a10e645e7d007d33a16c25e7ff1aa1eaaa12ddddb6
FLY_APP=$(var FLY_APP "$APP")
[ -n "${DEPLOY_TOKEN:-}" ] || die "Set the secret DEPLOY_TOKEN to a Fly token (infra/fly/README.md)."
export FLY_API_TOKEN=$DEPLOY_TOKEN

# fly ARGS...: flyctl in its pinned container; the token travels in the environment, the config in /w
FLY_DIR=$(mktemp -d)
fly() { docker run --rm -e FLY_API_TOKEN -v "$FLY_DIR:/w" -w /w "$FLYCTL_IMAGE" "$@"; }
# config APP: a minimal fly.toml: the port, HTTPS, and the /health check that gates traffic
config() {
  cat > "$FLY_DIR/fly.toml" <<TOML
app = "$1"
primary_region = "$(var FLY_REGION ams)"

[env]
  APP_VERSION = "$VERSION"
  PORT = "$PORT"

[http_service]
  internal_port = $PORT
  force_https = true
  auto_stop_machines = "stop"
  auto_start_machines = true
  min_machines_running = ${2:-1}

  [[http_service.checks]]
    method = "GET"
    path = "/health"
    interval = "10s"
    timeout = "5s"
    grace_period = "10s"
TOML
}
current_image() { fly releases --app "$FLY_APP" --image --json 2>/dev/null | jq -r '[.[] | select(.Status == "complete" or .Status == "succeeded")][0].ImageRef // empty'; }

cmd_push() {
  local tag="registry.fly.io/$FLY_APP:${PR:+pr-$PR-}$VERSION"
  printf '%s' "$FLY_API_TOKEN" | docker login registry.fly.io -u x --password-stdin >/dev/null
  docker tag app:local "$tag"
  docker push -q "$tag" >/dev/null
  out image "$(by_digest "$tag")"
}

cmd_preview_up() {
  local name="$FLY_APP-pr-${PR:?}"
  fly apps list --json | jq -e --arg n "$name" '.[] | select(.Name == $n)' >/dev/null ||
    fly apps create "$name" --org "$(var FLY_ORG personal)" >/dev/null
  config "$name" 0
  fly deploy --app "$name" --image "${IMAGE:?}" --ha=false --strategy immediate --yes >&2
  out url "https://$name.fly.dev"
}

cmd_preview_down() {
  local name="$FLY_APP-pr-${PR:?}"
  if fly apps list --json | jq -e --arg n "$name" '.[] | select(.Name == $n)' >/dev/null; then
    fly apps destroy "$name" --yes >/dev/null && log "removed $name"
  else log "no preview app $name"; fi
}

cmd_stage() {
  out live "$(current_image)"   # first, so a failed deploy still knows where to go back to
  out candidate "${IMAGE:?}"
  config "$FLY_APP"
  fly deploy --app "$FLY_APP" --image "$IMAGE" --strategy bluegreen --yes >&2
  out candidate_url "$(var PRODUCTION_URL "https://$FLY_APP.fly.dev")"
}

cmd_live_url() { out url "$(var PRODUCTION_URL "https://$FLY_APP.fly.dev")"; }

cmd_promote() { log "Fly moved traffic after the health check (blue/green); nothing to switch."; }

cmd_rollback() {
  local target=${TARGET:-} current
  current=$(current_image)
  if [ -z "$target" ]; then
    target=$(fly releases --app "$FLY_APP" --image --json | jq -r --arg c "$current" '[.[] | select(.ImageRef != $c and .ImageRef != null and .ImageRef != "")][0].ImageRef // empty')
  fi
  [ -n "$target" ] || die "No earlier image to roll back to (see: fly releases --image)."
  config "$FLY_APP"
  fly deploy --app "$FLY_APP" --image "$target" --strategy bluegreen --yes >&2
  out from "$current"
  out to "$target"
}

# A failed release: blue/green switched only if the health check passed, so go back to the image that was live.
cmd_discard() {
  if [ -n "${LIVE:-}" ] && [ "$(current_image)" != "$LIVE" ]; then TARGET=$LIVE cmd_rollback; else log "the previous image is still live"; fi
}

cmd_cleanup() { log "Fly keeps earlier images for rollback."; }
