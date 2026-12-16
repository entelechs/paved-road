# Adapter: Google Cloud Run. Set-up: infra/google-cloud-run/setup.sh.
# The workflow logs in first (google-github-actions/auth, Workload Identity Federation); this file only runs gcloud.
#
# Variables (per GitHub environment, so preview and production can live in separate projects):
#   GCP_PROJECT, GCP_REGION, GCP_ARTIFACT_REPO, RUNTIME_SERVICE_ACCOUNT (optional)
#   PREVIEW_ACCESS_MEMBERS  who may open previews through IAP, comma-separated, e.g. group:previews@example.com
# stage = deploy with --no-traffic and a tag (its own URL), promote = move traffic to that revision.

PROJECT=$(var GCP_PROJECT)
REGION=$(var GCP_REGION europe-west4)
G=(--project "$PROJECT" --region "$REGION" --quiet)
_registry() { echo "$REGION-docker.pkg.dev/$PROJECT/$(var GCP_ARTIFACT_REPO containers)"; }
_sa_flag() { local sa; sa=$(var RUNTIME_SERVICE_ACCOUNT); [ -z "$sa" ] || echo "--service-account=$sa"; }

cmd_push() {
  local img
  [ -n "$PROJECT" ] || die "Set the variable GCP_PROJECT."
  img="$(_registry)/$APP:${PR:+pr-$PR-}$VERSION"
  gcloud auth configure-docker "$REGION-docker.pkg.dev" --quiet >/dev/null 2>&1
  docker tag app:local "$img" && docker push -q "$img" >/dev/null
  img=$(by_digest "$img")
  out image "$img"
}

cmd_preview_up() {
  local url m sa envs members
  sa=$(_sa_flag)
  envs="APP_ENV=preview,APP_VERSION=$VERSION$(var PREVIEW_ENV_VARS | tr ' ' '\n' | sed '/^$/d; s/^/,/' | tr -d '\n')"
  if [ "$(var PREVIEW_PUBLIC)" = true ]; then
    # shellcheck disable=SC2086
    gcloud run deploy "$PREVIEW_NAME" "${G[@]}" --image "$IMAGE" --port "$PORT" $sa \
      --min-instances 0 --max-instances 1 --set-env-vars "$envs" --allow-unauthenticated >/dev/null
  else
    # IAP in front of the service: only PREVIEW_ACCESS_MEMBERS get in, with their Google/Workspace identity
    # shellcheck disable=SC2086
    gcloud beta run deploy "$PREVIEW_NAME" "${G[@]}" --image "$IMAGE" --port "$PORT" $sa \
      --min-instances 0 --max-instances 1 --set-env-vars "$envs" --no-allow-unauthenticated --iap >/dev/null
    members=$(need PREVIEW_ACCESS_MEMBERS)
    for m in ${members//,/ }; do
      gcloud iap web add-iam-policy-binding --project "$PROJECT" --region "$REGION" --resource-type=cloud-run \
        --service "$PREVIEW_NAME" --member "$m" --role roles/iap.httpsResourceAccessor --quiet >/dev/null
    done
  fi
  url=$(gcloud run services describe "$PREVIEW_NAME" "${G[@]}" --format='value(status.url)')
  out url "$url"
}

# Behind IAP /health is not reachable without a person signing in, so check Cloud Run's own readiness instead:
# the newest revision is ready and runs this version.
cmd_check_preview() {
  [ "$(var PREVIEW_PUBLIC)" = true ] && { wait_health "${URL:?}"; return; }
  local i s
  for i in $(seq 1 24); do
    s=$(gcloud run services describe "$PREVIEW_NAME" "${G[@]}" --format=json)
    if jq -e --arg v "$VERSION" '.status.latestReadyRevisionName == .status.latestCreatedRevisionName
          and any(.spec.template.spec.containers[0].env[]?; .name == "APP_VERSION" and .value == $v)' <<<"$s" >/dev/null; then
      log "ready: $(jq -r .status.latestReadyRevisionName <<<"$s")"; return 0
    fi
    log "attempt $i: not ready yet"; sleep 10
  done
  die "Preview $PREVIEW_NAME did not become ready with version $VERSION."
}

cmd_preview_down() {
  local t
  gcloud run services delete "$PREVIEW_NAME" "${G[@]}" >/dev/null 2>&1 || true
  for t in $(gcloud artifacts docker tags list "$(_registry)/$APP" --format='value(tag)' 2>/dev/null | sed 's#.*/##' | grep "^pr-$PR-" || true); do
    gcloud artifacts docker images delete "$(_registry)/$APP:$t" --delete-tags --quiet >/dev/null 2>&1 || true
  done
}

_svc() { gcloud run services describe "$APP" "${G[@]}" --format=json; }
_live() { _svc | jq -r '[.status.traffic[] | select(.percent == 100)][0].revisionName // empty'; }

cmd_stage() {
  local live tag s
  live=$(_live); tag="c-$VERSION"
  # shellcheck disable=SC2046
  gcloud run deploy "$APP" "${G[@]}" --image "$IMAGE" --port "$PORT" $(_sa_flag) --no-traffic --tag "$tag" \
    --update-env-vars "APP_ENV=production,APP_VERSION=$VERSION" >/dev/null
  s=$(_svc)
  out live "$live"
  out candidate "$(jq -r .status.latestCreatedRevisionName <<<"$s")"
  out candidate_url "$(jq -r --arg t "$tag" '.status.traffic[] | select(.tag == $t) | .url' <<<"$s")"
}

cmd_promote() { gcloud run services update-traffic "$APP" "${G[@]}" --to-revisions "${CANDIDATE:?}=100" >/dev/null; }

cmd_discard() {
  gcloud run services update-traffic "$APP" "${G[@]}" --remove-tags "c-$VERSION" >/dev/null 2>&1 || true
  gcloud run revisions delete "${CANDIDATE:?}" "${G[@]}" >/dev/null 2>&1 || true
}

cmd_rollback() {
  local live target=${TARGET:-}
  live=$(_live)
  [ -n "$target" ] || target=$(gcloud run revisions list --service "$APP" "${G[@]}" --format=json | jq -r --arg l "$live" '
    [.[] | select(.metadata.name != $l and any(.status.conditions[]; .type == "Ready" and .status == "True"))]
    | sort_by(.metadata.creationTimestamp) | last | .metadata.name // empty')
  [ -n "$target" ] || die "No previous ready revision to roll back to."
  gcloud run services update-traffic "$APP" "${G[@]}" --to-revisions "$target=100" >/dev/null
  out from "$live"; out to "$target"
}

# Idle revisions cost nothing on Cloud Run; only the candidate's tag (its extra URL) is removed.
cmd_cleanup() { gcloud run services update-traffic "$APP" "${G[@]}" --remove-tags "c-$VERSION" >/dev/null 2>&1 || true; }

cmd_live_url() {
  local u; u=$(var PRODUCTION_URL)
  [ -n "$u" ] || u=$(_svc | jq -r .status.url)
  out url "$u"
}
