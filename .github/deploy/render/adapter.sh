# Render, for apps in a container (kind: container). The pipeline builds and scans the image and pushes it to a
# registry. Render runs exactly that image, by digest, as an image-backed web service.
#   release    a deploy of the new image: Render starts it, waits for its health check and only then moves traffic
#              (zero downtime). There is no separate "staged" step, so the pipeline checks it right after the switch
#              and rolls back automatically if that check fails.
#   rollback   Render's rollback to the previous deploy, which it keeps
#   previews   a Render service preview per pull request (public: Render has no sign-in in front of it; set
#              PREVIEW_PUBLIC=true, or PREVIEWS=off for apps that must stay private before release)
# Variables: RENDER_SERVICE_ID, REGISTRY_IMAGE (e.g. ghcr.io/acme/shop), REGISTRY_USER.
# Secrets: DEPLOY_TOKEN (a Render API key), REGISTRY_PASSWORD (a token that may push to REGISTRY_IMAGE).
# Set-up: infra/render/README.md.

SERVICE=$(need RENDER_SERVICE_ID)
REPO=$(need REGISTRY_IMAGE)
[ -n "${DEPLOY_TOKEN:-}" ] || die "Set the secret DEPLOY_TOKEN to a Render API key (infra/render/README.md)."

api() { # api METHOD PATH [JSON]
  if [ $# -ge 3 ]; then
    curl -fsS -X "$1" -H "Authorization: Bearer $DEPLOY_TOKEN" -H 'Content-Type: application/json' --data "$3" "https://api.render.com/v1$2"
  else
    curl -fsS -X "$1" -H "Authorization: Bearer $DEPLOY_TOKEN" "https://api.render.com/v1$2"
  fi
}
live_deploy() { api GET "/services/$SERVICE/deploys?status=live&limit=1" | jq -r '.[0].deploy.id // empty'; }
# wait_deploy DEPLOY_ID [SERVICE]: until Render reports it live, or fail on a failed state
wait_deploy() {
  local id=$1 svc=${2:-$SERVICE} s i
  for i in $(seq 1 60); do
    s=$(api GET "/services/$svc/deploys/$id" | jq -r .status)
    case "$s" in
      live) log "deploy $id is live"; return 0 ;;
      *failed|canceled|deactivated) die "Render deploy $id ended as $s (see the service's Events in Render)." ;;
    esac
    log "attempt $i: $s"; sleep 10
  done
  die "Render deploy $id did not finish in 10 minutes."
}

cmd_push() {
  local tag="$REPO:${PR:+pr-$PR-}$VERSION"
  [ -n "${REGISTRY_PASSWORD:-}" ] || die "Set the secret REGISTRY_PASSWORD (a token that may push to $REPO)."
  printf '%s' "$REGISTRY_PASSWORD" | docker login "${REPO%%/*}" -u "$(need REGISTRY_USER)" --password-stdin >/dev/null
  docker tag app:local "$tag"
  docker push -q "$tag" >/dev/null
  out image "$(by_digest "$tag")"
}

cmd_preview_up() {
  local name="$PREVIEW_NAME" existing res svc deploy
  existing=$(api GET "/services?name=$name&includePreviews=true&limit=20" | jq -r --arg n "$name" '.[] | select(.service.name == $n) | .service.id' | head -1)
  if [ -n "$existing" ]; then
    res=$(api POST "/services/$existing/deploys" "$(jq -nc --arg i "${IMAGE:?}" '{imageUrl: $i}')")
    svc=$existing; deploy=$(jq -r .id <<<"$res")
  else
    res=$(api POST "/services/$SERVICE/preview" "$(jq -nc --arg i "${IMAGE:?}" --arg n "$name" '{imagePath: $i, name: $n}')")
    svc=$(jq -r .service.id <<<"$res"); deploy=$(jq -r .deployId <<<"$res")
  fi
  wait_deploy "$deploy" "$svc"
  out url "$(api GET "/services/$svc" | jq -r .serviceDetails.url)"
}

cmd_preview_down() {
  local ids id
  ids=$(api GET "/services?name=$PREVIEW_NAME&includePreviews=true&limit=20" | jq -r --arg n "$PREVIEW_NAME" '.[] | select(.service.name == $n) | .service.id')
  for id in $ids; do api DELETE "/services/$id" >/dev/null && log "removed preview $id"; done
  [ -n "$ids" ] || log "no preview for PR ${PR:-}"
}

cmd_stage() {
  local live res id
  live=$(live_deploy)
  res=$(api POST "/services/$SERVICE/deploys" "$(jq -nc --arg i "${IMAGE:?}" '{imageUrl: $i}')")
  id=$(jq -r .id <<<"$res")
  out live "$live"        # written first, so a failed deploy below still knows where to go back to
  out candidate "$id"
  wait_deploy "$id"
  out candidate_url "$(cmd_live_url_value)"
}

cmd_live_url_value() { var PRODUCTION_URL "$(api GET "/services/$SERVICE" | jq -r .serviceDetails.url)"; }
cmd_live_url() { out url "$(cmd_live_url_value)"; }

cmd_promote() { log "Render already moved traffic after its health check; nothing to switch."; }

cmd_rollback() {
  local target=${TARGET:-} current
  current=$(live_deploy)
  if [ -z "$target" ]; then
    target=$(api GET "/services/$SERVICE/deploys?limit=20" | jq -r --arg c "$current" '[.[].deploy | select(.id != $c and .image != null and (.status == "live" or .status == "deactivated"))][0].id // empty')
  fi
  [ -n "$target" ] || die "No earlier deploy to roll back to."
  api POST "/services/$SERVICE/rollback" "$(jq -nc --arg d "$target" '{deployId: $d}')" >/dev/null
  log "rolling back to $target"
  out from "$current"
  out to "$target"
}

# A failed release: Render switched only if the health check passed, so go back to the version that was live.
cmd_discard() {
  if [ -n "${LIVE:-}" ] && [ "$(live_deploy)" != "$LIVE" ]; then TARGET=$LIVE cmd_rollback; else log "the previous version is still live"; fi
}

cmd_cleanup() { log "Render keeps earlier deploys for rollback."; }
