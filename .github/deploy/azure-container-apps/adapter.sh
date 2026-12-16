# Adapter: Azure Container Apps. Set-up: infra/azure-container-apps/setup.sh.
# The workflow logs in first (azure/login, OIDC); this file only runs `az`.
#
# Variables: ACR_NAME, RESOURCE_GROUP, CONTAINERAPPS_ENV, PULL_IDENTITY_ID (put these per GitHub environment:
#            `preview` and `production` each get their own), PREVIEW_AUTH_APP_ID, AZURE_TENANT_ID
# Secrets:   PREVIEW_AUTH_CLIENT_SECRET (environment `preview`)
# Production runs in multiple-revision mode: stage = new revision with 0% traffic, promote = move traffic.

az extension add --name containerapp --upgrade --only-show-errors >/dev/null 2>&1 || true
RG=$(var RESOURCE_GROUP)

cmd_push() {
  local acr img
  acr=$(need ACR_NAME)
  img="$acr.azurecr.io/$APP:${PR:+pr-$PR-}$VERSION"
  az acr login --name "$acr" >/dev/null
  docker tag app:local "$img" && docker push -q "$img" >/dev/null
  img=$(by_digest "$img")
  out image "$img"
}

cmd_preview_up() {
  local env pull acr fqdn envs
  env=$(need CONTAINERAPPS_ENV); pull=$(need PULL_IDENTITY_ID); acr=$(need ACR_NAME)
  envs="APP_ENV=preview APP_VERSION=$VERSION PORT=$PORT $(var PREVIEW_ENV_VARS)"
  # shellcheck disable=SC2086 # envs is a list of KEY=VALUE words
  if az containerapp show -n "$PREVIEW_NAME" -g "$RG" >/dev/null 2>&1; then
    az containerapp update -n "$PREVIEW_NAME" -g "$RG" --image "$IMAGE" --set-env-vars $envs --only-show-errors >/dev/null
  else
    az containerapp create -n "$PREVIEW_NAME" -g "$RG" --environment "$env" --image "$IMAGE" \
      --user-assigned "$pull" --registry-server "$acr.azurecr.io" --registry-identity "$pull" \
      --ingress external --target-port "$PORT" --min-replicas 0 --max-replicas 1 \
      --env-vars $envs --tags "pr=$PR" --only-show-errors >/dev/null
  fi
  fqdn=$(az containerapp show -n "$PREVIEW_NAME" -g "$RG" --query properties.configuration.ingress.fqdn -o tsv)
  [ "$(var PREVIEW_PUBLIC)" = true ] || _preview_signin "$fqdn"
  out url "https://$fqdn"
}

# Entra ID sign-in (Easy Auth) in front of the preview. Each preview has its own host, so its callback is added to
# the one app registration the preview identity owns (Graph: Application.ReadWrite.OwnedBy).
_preview_signin() {
  local fqdn=$1 app tenant cb uris
  app=$(need PREVIEW_AUTH_APP_ID); tenant=$(need AZURE_TENANT_ID)
  [ -n "${PREVIEW_AUTH_CLIENT_SECRET:-}" ] || die "Set the secret PREVIEW_AUTH_CLIENT_SECRET in the environment 'preview'."
  cb="https://$fqdn/.auth/login/aad/callback"
  uris=$(az ad app show --id "$app" --query web.redirectUris -o tsv)
  # shellcheck disable=SC2086
  printf '%s\n' "$uris" | grep -qxF "$cb" || az ad app update --id "$app" --web-redirect-uris $uris "$cb"
  az containerapp auth microsoft update -n "$PREVIEW_NAME" -g "$RG" --client-id "$app" \
    --client-secret "$PREVIEW_AUTH_CLIENT_SECRET" --tenant-id "$tenant" --yes --only-show-errors >/dev/null
  az containerapp auth update -n "$PREVIEW_NAME" -g "$RG" --enabled true \
    --unauthenticated-client-action RedirectToLoginPage --redirect-provider AzureActiveDirectory \
    --excluded-paths /health --only-show-errors >/dev/null
}

cmd_preview_down() {
  local fqdn app keep acr t
  fqdn=$(az containerapp show -n "$PREVIEW_NAME" -g "$RG" --query properties.configuration.ingress.fqdn -o tsv 2>/dev/null || true)
  az containerapp delete -n "$PREVIEW_NAME" -g "$RG" --yes --only-show-errors || true
  app=$(var PREVIEW_AUTH_APP_ID)
  if [ -n "$fqdn" ] && [ -n "$app" ]; then
    keep=$(az ad app show --id "$app" --query web.redirectUris -o tsv | grep -vxF "https://$fqdn/.auth/login/aad/callback" || true)
    # shellcheck disable=SC2086
    if [ -n "$keep" ]; then az ad app update --id "$app" --web-redirect-uris $keep
    else az ad app update --id "$app" --set 'web.redirectUris=[]'; fi
  fi
  acr=$(need ACR_NAME)
  for t in $(az acr repository show-tags -n "$acr" --repository "$APP" -o tsv 2>/dev/null | grep "^pr-$PR-" || true); do
    az acr repository delete -n "$acr" --image "$APP:$t" --yes >/dev/null
  done
}

_live() { az containerapp ingress traffic show -n "$APP" -g "$RG" --query "max_by([], &weight).revisionName" -o tsv; }

cmd_stage() {
  local live suffix new state fqdn i
  live=$(_live)
  suffix="r${GITHUB_RUN_NUMBER:-0}-$VERSION"
  az containerapp update -n "$APP" -g "$RG" --image "$IMAGE" --revision-suffix "$suffix" \
    --set-env-vars "APP_VERSION=$VERSION" "APP_ENV=production" "PORT=$PORT" --only-show-errors >/dev/null
  new="$APP--$suffix"
  for i in $(seq 1 30); do
    state=$(az containerapp revision show -n "$APP" -g "$RG" --revision "$new" --query properties.runningState -o tsv)
    case "$state" in Running|RunningAtMaxScale) break;; Failed|Degraded) die "Revision $new is $state.";; esac
    log "revision $new: $state ($i)"; sleep 10
  done
  fqdn=$(az containerapp revision show -n "$APP" -g "$RG" --revision "$new" --query properties.fqdn -o tsv)
  out live "$live"; out candidate "$new"; out candidate_url "https://$fqdn"
}

_traffic_to() { # _traffic_to NEW [OLD]
  local w="$1=100"
  [ -n "${2:-}" ] && [ "$2" != "$1" ] && w="$w $2=0"
  # shellcheck disable=SC2086
  az containerapp ingress traffic set -n "$APP" -g "$RG" --revision-weight $w --only-show-errors >/dev/null
}

cmd_promote() { _traffic_to "${CANDIDATE:?}" "${LIVE:-}"; }

cmd_discard() { az containerapp revision deactivate -n "$APP" -g "$RG" --revision "${CANDIDATE:?}" --only-show-errors || true; }

cmd_rollback() {
  local live target=${TARGET:-}
  live=$(_live)
  [ -n "$target" ] || target=$(az containerapp revision list -n "$APP" -g "$RG" \
    --query "reverse(sort_by([?properties.active && name!='$live'], &properties.createdTime))[0].name" -o tsv)
  [ -n "$target" ] || die "No previous active revision to roll back to."
  az containerapp revision activate -n "$APP" -g "$RG" --revision "$target" --only-show-errors >/dev/null || true
  _traffic_to "$target" "$live"
  out from "$live"; out to "$target"
}

cmd_cleanup() {
  local r
  for r in $(az containerapp revision list -n "$APP" -g "$RG" --query "[?properties.active].name" -o tsv); do
    [ "$r" = "${CANDIDATE:-}" ] || [ "$r" = "${LIVE:-}" ] || \
      az containerapp revision deactivate -n "$APP" -g "$RG" --revision "$r" --only-show-errors
  done
}

cmd_live_url() {
  local u; u=$(var PRODUCTION_URL)
  [ -n "$u" ] || u="https://$(az containerapp show -n "$APP" -g "$RG" --query properties.configuration.ingress.fqdn -o tsv)"
  out url "$u"
}
