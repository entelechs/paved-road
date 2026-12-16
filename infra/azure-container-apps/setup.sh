#!/usr/bin/env bash
# One-time Azure set-up for DEPLOY_TARGET=azure-container-apps, in the client's own tenant and subscription.
# Run as Owner of the subscription; step 4 also needs an Entra Privileged Role Administrator (or Global Administrator).
# Safe to run again, also on an app set up before v0.7.0 (it adopts the existing resources). Read it first: every resource it makes is listed here or in the .bicep files, nothing else.
#
#   GH_REPO=<org>/<repo> APP_NAME=shop ALERT_EMAIL=it@client.example LOCATION=westeurope ./infra/azure-container-apps/setup.sh
#
# The Azure resources are described in two files (infrastructure as code), deployed by apply.sh:
#   preview.bicep  rg-<app>-preview: Container Apps environment and logs for previews, the preview identities
#                  (id-<app>-gh-preview, trusted only for the GitHub environment `preview`), a budget
#   prod.bicep     rg-<app>-prod: registry, logs, Container Apps environment, the release identity (trusted only for
#                  the GitHub environment `production`), registry rights, alerts to ALERT_EMAIL, a budget
# This script adds what does not belong in those files:
#   settings.env       the values above, to commit (no secrets)
#   production app     created once with a placeholder; from then on the release workflow owns its image and traffic
#   app registration   "<app> previews": Entra sign-in in front of every preview, only assigned people get in
# then prints (or with SET_GH_VARS=1 sets) the GitHub variables per environment and the one secret.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
PORT=${PORT:-8080}
SUB=$(az account show --query id -o tsv)
TENANT=$(az account show --query tenantId -o tsv)
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }

say "1. Settings (settings.env)"
if [ -f "$HERE/settings.env" ]; then
  asked=("${GH_REPO:-}" "${APP_NAME:-}" "${ALERT_EMAIL:-}")
  # shellcheck source=/dev/null
  . "$HERE/settings.env"
  # an existing settings.env wins; say so when the command line asks for something else
  i=0
  for k in GH_REPO APP_NAME ALERT_EMAIL; do
    want=${asked[$i]}; i=$((i + 1))
    if [ -n "$want" ] && [ "$want" != "${!k}" ]; then
      echo "  note: settings.env has $k=${!k}, not $want. Edit settings.env to change it, or answer N."
    fi
  done
  NEW_SETTINGS=
else
  : "${GH_REPO:?set GH_REPO=owner/repo}"
  : "${APP_NAME:?set APP_NAME (lowercase letters, digits, dashes)}"
  : "${ALERT_EMAIL:?set ALERT_EMAIL (who gets alerts and budget mails; a shared mailbox is best)}"
  NEW_SETTINGS=$(cat <<SETTINGS
# The Azure infrastructure's settings, read by apply.sh and the drift check. No secrets: commit it, and change it
# only through a pull request, then run apply.sh.
APP_NAME=$APP_NAME
GH_REPO=$GH_REPO
LOCATION=${LOCATION:-westeurope}
ALERT_EMAIL=$ALERT_EMAIL
BUDGET_PROD=${BUDGET_PROD:-200}
BUDGET_PREVIEW=${BUDGET_PREVIEW:-50}
LOG_RETENTION_DAYS=${LOG_RETENTION_DAYS:-90}
PREVIEW_LOG_RETENTION_DAYS=${PREVIEW_LOG_RETENTION_DAYS:-30}
BUDGET_START=$(date -u +%Y-%m-01)
SETTINGS
)
fi
RG_PROD=rg-$APP_NAME-prod
RG_PREV=rg-$APP_NAME-preview
{ [ -n "$NEW_SETTINGS" ] && echo "$NEW_SETTINGS" || cat "$HERE/settings.env"; } | grep -v '^#' | sed 's/^/  /'
say "Subscription $SUB, tenant $TENANT"
read -r -p "Continue? [y/N] " ok; [ "$ok" = y ] || exit 1
if [ -n "$NEW_SETTINGS" ]; then
  echo "$NEW_SETTINGS" > "$HERE/settings.env"
  echo "  settings.env written; commit it."
fi
az extension add --name containerapp --upgrade --only-show-errors
for ns in Microsoft.App Microsoft.OperationalInsights Microsoft.ContainerRegistry Microsoft.Insights Microsoft.Consumption; do
  az provider register -n "$ns" --wait
done

say "2. Infrastructure from the .bicep files"
# An installation from before v0.7.0 made its role assignments by hand, under random names. The .bicep files declare
# the same ones under fixed names, which Azure refuses as duplicates. Remove the old ones once; apply.sh recreates them
# a moment later (the identities briefly have no rights; run this outside a release).
if ! az deployment group show -g "$RG_PROD" -n prod --query id -o tsv >/dev/null 2>&1; then
  for spec in "$RG_PROD id-$APP_NAME-gh-release" "$RG_PROD id-$APP_NAME-pull-prod" \
              "$RG_PREV id-$APP_NAME-gh-preview" "$RG_PREV id-$APP_NAME-pull-preview"; do
    set -- $spec
    pid=$(az identity show -g "$1" -n "$2" --query principalId -o tsv 2>/dev/null || true)
    [ -n "$pid" ] || continue
    ids=$(az role assignment list --assignee "$pid" --all \
      --query "[?roleDefinitionName=='Contributor' || starts_with(roleDefinitionName, 'Acr')].id" -o tsv)
    if [ -n "$ids" ]; then
      echo "  adopting $2: removing $(echo "$ids" | wc -l | tr -d ' ') hand-made role assignment(s)"
      echo "$ids" | xargs az role assignment delete --ids
    fi
  done
fi
"$HERE/apply.sh"
ACR=$(az deployment group show -g "$RG_PROD" -n prod --query properties.outputs.acrName.value -o tsv)
PULL_PROD_ID=$(az deployment group show -g "$RG_PROD" -n prod --query properties.outputs.pullIdentityId.value -o tsv)
GH_REL_CLIENT=$(az deployment group show -g "$RG_PROD" -n prod --query properties.outputs.ghClientId.value -o tsv)
GH_PREV_CLIENT=$(az deployment group show -g "$RG_PREV" -n preview --query properties.outputs.ghClientId.value -o tsv)
GH_PREV_PID=$(az deployment group show -g "$RG_PREV" -n preview --query properties.outputs.ghPrincipalId.value -o tsv)
PULL_PREV_ID=$(az deployment group show -g "$RG_PREV" -n preview --query properties.outputs.pullIdentityId.value -o tsv)
PULL_PREV_PID=$(az deployment group show -g "$RG_PREV" -n preview --query properties.outputs.pullPrincipalId.value -o tsv)

say "3. Production app (once; multiple revisions for blue/green)"
if ! az containerapp show -n "$APP_NAME" -g "$RG_PROD" --query id -o tsv >/dev/null 2>&1; then
  # The placeholder listens on port 80, not $PORT, so it shows as unhealthy until the first release replaces it.
  # Role assignments can take a minute to reach the registry; retry the pull a few times.
  for i in 1 2 3 4 5; do
    az containerapp create -n "$APP_NAME" -g "$RG_PROD" --environment "cae-$APP_NAME-prod" \
      --image mcr.microsoft.com/k8se/quickstart:latest \
      --user-assigned "$PULL_PROD_ID" --registry-server "$ACR.azurecr.io" --registry-identity "$PULL_PROD_ID" \
      --ingress external --target-port "$PORT" --min-replicas 1 --max-replicas 5 --revisions-mode multiple -o none && break
    echo "  retrying in 30s ($i)"; sleep 30
  done
  FIRST=$(az containerapp revision list -n "$APP_NAME" -g "$RG_PROD" --query "[0].name" -o tsv)
  az containerapp ingress traffic set -n "$APP_NAME" -g "$RG_PROD" --revision-weight "$FIRST=100" -o none
  echo "  created; adding its alerts"
  ONLY=prod "$HERE/apply.sh"
else
  echo "  exists; left alone"
fi
PROD_FQDN=$(az containerapp show -n "$APP_NAME" -g "$RG_PROD" --query properties.configuration.ingress.fqdn -o tsv)

say "4. Sign-in for previews (Entra app registration, assignment required)"
AUTH_SECRET=
AUTH_APP_ID=$(az ad app list --display-name "$APP_NAME previews" --query "[0].appId" -o tsv)
if [ -z "$AUTH_APP_ID" ]; then
  AUTH_APP_ID=$(az ad app create --display-name "$APP_NAME previews" --sign-in-audience AzureADMyOrg \
    --enable-id-token-issuance true --query appId -o tsv)
  AUTH_SP_ID=$(az ad sp create --id "$AUTH_APP_ID" --query id -o tsv)
  az ad sp update --id "$AUTH_SP_ID" --set appRoleAssignmentRequired=true
  AUTH_SECRET=$(az ad app credential reset --id "$AUTH_APP_ID" --display-name github-previews --years 1 --query password -o tsv)
  # the preview identity may edit this one registration's callback list, and nothing else in Entra
  az ad app owner add --id "$AUTH_APP_ID" --owner-object-id "$GH_PREV_PID"
  GRAPH_SP=$(az ad sp show --id 00000003-0000-0000-c000-000000000000 --query id -o tsv)
  ROLE_ID=$(az ad sp show --id 00000003-0000-0000-c000-000000000000 \
    --query "appRoles[?value=='Application.ReadWrite.OwnedBy'].id | [0]" -o tsv)
  az rest --method POST --uri "https://graph.microsoft.com/v1.0/servicePrincipals/$GH_PREV_PID/appRoleAssignments" \
    --body "{\"principalId\":\"$GH_PREV_PID\",\"resourceId\":\"$GRAPH_SP\",\"appRoleId\":\"$ROLE_ID\"}" -o none
else
  echo "  exists ($AUTH_APP_ID); left alone. A new secret: az ad app credential reset --id $AUTH_APP_ID --append"
fi

say "Done. GitHub settings for $GH_REPO"
REPO_VARS=("DEPLOY_TARGET=azure-container-apps" "APP_NAME=$APP_NAME" "APP_PORT=$PORT" "AZURE_TENANT_ID=$TENANT" "AZURE_SUBSCRIPTION_ID=$SUB" "ACR_NAME=$ACR")
PREVIEW_VARS=("AZURE_CLIENT_ID=$GH_PREV_CLIENT" "RESOURCE_GROUP=$RG_PREV" "CONTAINERAPPS_ENV=cae-$APP_NAME-preview" \
  "PULL_IDENTITY_ID=$PULL_PREV_ID" "PREVIEW_AUTH_APP_ID=$AUTH_APP_ID")
# the two PREVIEW_*_PRINCIPAL_ID values let the drift check compare prod.bicep without seeing the preview group
PROD_VARS=("AZURE_CLIENT_ID=$GH_REL_CLIENT" "RESOURCE_GROUP=$RG_PROD" \
  "PREVIEW_GH_PRINCIPAL_ID=$GH_PREV_PID" "PREVIEW_PULL_PRINCIPAL_ID=$PULL_PREV_PID")
if [ "${SET_GH_VARS:-0}" = 1 ]; then
  for kv in "${REPO_VARS[@]}";    do gh variable set "${kv%%=*}" --repo "$GH_REPO" --body "${kv#*=}"; done
  for kv in "${PREVIEW_VARS[@]}"; do gh variable set "${kv%%=*}" --repo "$GH_REPO" --env preview --body "${kv#*=}"; done
  for kv in "${PROD_VARS[@]}";    do gh variable set "${kv%%=*}" --repo "$GH_REPO" --env production --body "${kv#*=}"; done
  [ -z "$AUTH_SECRET" ] || gh secret set PREVIEW_AUTH_CLIENT_SECRET --repo "$GH_REPO" --env preview --body "$AUTH_SECRET"
  echo "Variables set (run infra/github-settings.sh first, so the environments exist)."
else
  printf 'Repository variables:\n';            printf '  %s\n' "${REPO_VARS[@]}"
  printf 'Environment "preview" variables:\n';    printf '  %s\n' "${PREVIEW_VARS[@]}"
  printf 'Environment "production" variables:\n'; printf '  %s\n' "${PROD_VARS[@]}"
  if [ -n "$AUTH_SECRET" ]; then
    echo "Environment \"preview\" secret PREVIEW_AUTH_CLIENT_SECRET (shown once; store it in GitHub and the vault):"
    echo "  $AUTH_SECRET"
  fi
fi
cat <<NEXT

Still by hand:
  - Commit infra/azure-container-apps/settings.env through a pull request.
  - Entra: Enterprise applications → "$APP_NAME previews" → Users and groups: add the group that may open previews.
  - GitHub: once it serves real traffic, set PRODUCTION_URL (now https://$PROD_FQDN) for monitoring and ZAP.
  - The client secret expires in one year: put the renewal in the calendar.
  - Later infrastructure changes: edit the .bicep files or settings.env in a pull request, then WHAT_IF=1 ./apply.sh
    and ./apply.sh. The weekly drift check reports anything changed by hand in the portal.
NEXT
