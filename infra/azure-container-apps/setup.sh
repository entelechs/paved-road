#!/usr/bin/env bash
# One-time Azure set-up for DEPLOY_TARGET=azure-container-apps, in the client's own tenant and subscription.
# Run as Owner of the subscription; step 6 also needs an Entra Privileged Role Administrator (or Global Administrator).
# Read it first: every resource it makes is listed here, nothing else is touched.
#
#   GH_REPO=<org>/<repo> APP_NAME=shop ALERT_EMAIL=it@client.example LOCATION=westeurope ./infra/azure-container-apps/setup.sh
#
# Makes:
#   rg-<app>-prod     registry (ACR), Log Analytics, Container Apps environment, the production app (multiple revisions)
#   rg-<app>-preview  registry use, Container Apps environment for previews (scale to zero)
#   identities        id-<app>-pull-{prod,preview}  AcrPull, used by the apps to pull their image
#                     id-<app>-gh-preview  trusted only for the GitHub environment `preview`: preview RG + AcrPush
#                     id-<app>-gh-release  trusted only for the GitHub environment `production`: prod RG + AcrPush
#   app registration  "<app> previews": Entra sign-in in front of every preview, only assigned people get in
#   alerts            action group mailing ALERT_EMAIL; alerts on 5xx errors and restarts of the production app
#   budgets           monthly cost budgets on both resource groups, mail at 80% and 100% (BUDGET_PROD, BUDGET_PREVIEW)
# then prints (or with SET_GH_VARS=1 sets) the GitHub variables per environment and the one secret.
set -euo pipefail

: "${GH_REPO:?set GH_REPO=owner/repo}"
: "${APP_NAME:?set APP_NAME (lowercase letters, digits, dashes)}"
: "${ALERT_EMAIL:?set ALERT_EMAIL (who gets alerts and budget mails; a shared mailbox is best)}"
LOCATION=${LOCATION:-westeurope}
PORT=${PORT:-8080}
BUDGET_PROD=${BUDGET_PROD:-200}         # per month, in the subscription's billing currency
BUDGET_PREVIEW=${BUDGET_PREVIEW:-50}
LOG_RETENTION_DAYS=${LOG_RETENTION_DAYS:-90}
SUB=$(az account show --query id -o tsv)
TENANT=$(az account show --query tenantId -o tsv)
RG_PROD=rg-$APP_NAME-prod
RG_PREV=rg-$APP_NAME-preview
ACR=$(echo "acr${APP_NAME}${SUB:0:6}" | tr -cd 'a-z0-9' | cut -c1-50)   # globally unique, letters and digits only
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }

say "Subscription $SUB, tenant $TENANT, repo $GH_REPO, app $APP_NAME, region $LOCATION"
read -r -p "Continue? [y/N] " ok; [ "$ok" = y ] || exit 1
az extension add --name containerapp --upgrade --only-show-errors
az provider register -n Microsoft.App --wait
az provider register -n Microsoft.OperationalInsights --wait

say "1. Resource groups, registry, logging"
az group create -n "$RG_PROD" -l "$LOCATION" -o none
az group create -n "$RG_PREV" -l "$LOCATION" -o none
az acr create -n "$ACR" -g "$RG_PROD" --sku Standard --admin-enabled false -o none
ACR_ID=$(az acr show -n "$ACR" --query id -o tsv)
az monitor log-analytics workspace create -g "$RG_PROD" -n "log-$APP_NAME" -l "$LOCATION" --retention-time "$LOG_RETENTION_DAYS" -o none
LAW_ID=$(az monitor log-analytics workspace show -g "$RG_PROD" -n "log-$APP_NAME" --query customerId -o tsv)
LAW_KEY=$(az monitor log-analytics workspace get-shared-keys -g "$RG_PROD" -n "log-$APP_NAME" --query primarySharedKey -o tsv)

say "2. Container Apps environments"
az containerapp env create -n "cae-$APP_NAME-prod" -g "$RG_PROD" -l "$LOCATION" \
  --logs-workspace-id "$LAW_ID" --logs-workspace-key "$LAW_KEY" -o none
az containerapp env create -n "cae-$APP_NAME-preview" -g "$RG_PREV" -l "$LOCATION" \
  --logs-workspace-id "$LAW_ID" --logs-workspace-key "$LAW_KEY" -o none

say "3. Pull identities (the apps pull their own image; no registry passwords)"
mkid() { az identity create -n "$1" -g "$2" -l "$LOCATION" -o none; az identity show -n "$1" -g "$2" --query "$3" -o tsv; }
role() { az role assignment create --assignee-object-id "$1" --assignee-principal-type ServicePrincipal --role "$2" --scope "$3" -o none; }
PULL_PROD_ID=$(mkid "id-$APP_NAME-pull-prod" "$RG_PROD" id)
PULL_PREV_ID=$(mkid "id-$APP_NAME-pull-preview" "$RG_PREV" id)
for id in "$PULL_PROD_ID" "$PULL_PREV_ID"; do role "$(az identity show --ids "$id" --query principalId -o tsv)" AcrPull "$ACR_ID"; done

say "4. GitHub identities (OIDC: Azure trusts only these GitHub environments of this repository)"
GH_PREV_CLIENT=$(mkid "id-$APP_NAME-gh-preview" "$RG_PREV" clientId)
GH_PREV_PID=$(az identity show -n "id-$APP_NAME-gh-preview" -g "$RG_PREV" --query principalId -o tsv)
GH_REL_CLIENT=$(mkid "id-$APP_NAME-gh-release" "$RG_PROD" clientId)
GH_REL_PID=$(az identity show -n "id-$APP_NAME-gh-release" -g "$RG_PROD" --query principalId -o tsv)
az identity federated-credential create -n github-preview --identity-name "id-$APP_NAME-gh-preview" -g "$RG_PREV" \
  --issuer https://token.actions.githubusercontent.com --subject "repo:$GH_REPO:environment:preview" \
  --audiences api://AzureADTokenExchange -o none
az identity federated-credential create -n github-production --identity-name "id-$APP_NAME-gh-release" -g "$RG_PROD" \
  --issuer https://token.actions.githubusercontent.com --subject "repo:$GH_REPO:environment:production" \
  --audiences api://AzureADTokenExchange -o none
role "$GH_PREV_PID" Contributor "$(az group show -n "$RG_PREV" --query id -o tsv)"
role "$GH_PREV_PID" AcrPush "$ACR_ID"
role "$GH_PREV_PID" AcrDelete "$ACR_ID"          # removes a closed PR's images
role "$GH_REL_PID" Contributor "$(az group show -n "$RG_PROD" --query id -o tsv)"
role "$GH_REL_PID" AcrPush "$ACR_ID"

say "5. Production app (multiple revisions for blue/green)"
# The placeholder image listens on port 80, not $PORT, so it shows as unhealthy until the first release replaces it.
az containerapp create -n "$APP_NAME" -g "$RG_PROD" --environment "cae-$APP_NAME-prod" \
  --image mcr.microsoft.com/k8se/quickstart:latest \
  --user-assigned "$PULL_PROD_ID" --registry-server "$ACR.azurecr.io" --registry-identity "$PULL_PROD_ID" \
  --ingress external --target-port "$PORT" --min-replicas 1 --max-replicas 5 --revisions-mode multiple -o none
FIRST=$(az containerapp revision list -n "$APP_NAME" -g "$RG_PROD" --query "[0].name" -o tsv)
az containerapp ingress traffic set -n "$APP_NAME" -g "$RG_PROD" --revision-weight "$FIRST=100" -o none
PROD_FQDN=$(az containerapp show -n "$APP_NAME" -g "$RG_PROD" --query properties.configuration.ingress.fqdn -o tsv)

say "6. Sign-in for previews (Entra app registration, assignment required)"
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

say "7. Alerts on the production app (mail to $ALERT_EMAIL)"
APP_ID=$(az containerapp show -n "$APP_NAME" -g "$RG_PROD" --query id -o tsv)
az monitor action-group create -g "$RG_PROD" -n "ag-$APP_NAME" --short-name "$(echo "$APP_NAME" | cut -c1-12)" \
  --action email ops "$ALERT_EMAIL" -o none
az monitor metrics alert create -g "$RG_PROD" -n "alert-$APP_NAME-5xx" --scopes "$APP_ID" --action "ag-$APP_NAME" \
  --condition "total Requests > 10 where statusCodeCategory includes 5xx" --window-size 5m --evaluation-frequency 1m \
  --severity 2 --description "More than 10 server errors in 5 minutes: see docs/runbooks/incident.md" -o none
az monitor metrics alert create -g "$RG_PROD" -n "alert-$APP_NAME-restarts" --scopes "$APP_ID" --action "ag-$APP_NAME" \
  --condition "total RestartCount > 3" --window-size 15m --evaluation-frequency 5m \
  --severity 2 --description "The app keeps restarting: see docs/runbooks/incident.md" -o none

say "8. Monthly budgets (mail at 80% and 100% of actual cost)"
budget() { # budget RESOURCE_GROUP AMOUNT
  az rest --method PUT -o none \
    --uri "https://management.azure.com/subscriptions/$SUB/resourceGroups/$1/providers/Microsoft.Consumption/budgets/budget-$1?api-version=2023-05-01" \
    --body "{\"properties\":{\"category\":\"Cost\",\"amount\":$2,\"timeGrain\":\"Monthly\",
      \"timePeriod\":{\"startDate\":\"$(date -u +%Y-%m-01)T00:00:00Z\"},
      \"notifications\":{
        \"actual80\":{\"enabled\":true,\"operator\":\"GreaterThan\",\"threshold\":80,\"thresholdType\":\"Actual\",\"contactEmails\":[\"$ALERT_EMAIL\"]},
        \"actual100\":{\"enabled\":true,\"operator\":\"GreaterThan\",\"threshold\":100,\"thresholdType\":\"Actual\",\"contactEmails\":[\"$ALERT_EMAIL\"]}}}}"
}
budget "$RG_PROD" "$BUDGET_PROD"
budget "$RG_PREV" "$BUDGET_PREVIEW"

say "Done. GitHub settings for $GH_REPO"
REPO_VARS=("DEPLOY_TARGET=azure-container-apps" "APP_NAME=$APP_NAME" "APP_PORT=$PORT" "AZURE_TENANT_ID=$TENANT" "AZURE_SUBSCRIPTION_ID=$SUB" "ACR_NAME=$ACR")
PREVIEW_VARS=("AZURE_CLIENT_ID=$GH_PREV_CLIENT" "RESOURCE_GROUP=$RG_PREV" "CONTAINERAPPS_ENV=cae-$APP_NAME-preview" \
  "PULL_IDENTITY_ID=$PULL_PREV_ID" "PREVIEW_AUTH_APP_ID=$AUTH_APP_ID")
PROD_VARS=("AZURE_CLIENT_ID=$GH_REL_CLIENT" "RESOURCE_GROUP=$RG_PROD")
if [ "${SET_GH_VARS:-0}" = 1 ]; then
  for kv in "${REPO_VARS[@]}";    do gh variable set "${kv%%=*}" --repo "$GH_REPO" --body "${kv#*=}"; done
  for kv in "${PREVIEW_VARS[@]}"; do gh variable set "${kv%%=*}" --repo "$GH_REPO" --env preview --body "${kv#*=}"; done
  for kv in "${PROD_VARS[@]}";    do gh variable set "${kv%%=*}" --repo "$GH_REPO" --env production --body "${kv#*=}"; done
  gh secret set PREVIEW_AUTH_CLIENT_SECRET --repo "$GH_REPO" --env preview --body "$AUTH_SECRET"
  echo "Variables and the secret are set (run infra/github-settings.sh first, so the environments exist)."
else
  printf 'Repository variables:\n';            printf '  %s\n' "${REPO_VARS[@]}"
  printf 'Environment "preview" variables:\n';    printf '  %s\n' "${PREVIEW_VARS[@]}"
  printf 'Environment "production" variables:\n'; printf '  %s\n' "${PROD_VARS[@]}"
  echo "Environment \"preview\" secret PREVIEW_AUTH_CLIENT_SECRET (shown once; store it in GitHub and the vault):"
  echo "  $AUTH_SECRET"
fi
cat <<EOF

Still by hand:
  - Entra: Enterprise applications → "$APP_NAME previews" → Users and groups: add the group that may open previews.
  - GitHub: once it serves real traffic, set PRODUCTION_URL (now https://$PROD_FQDN) for monitoring and ZAP.
  - The client secret expires in one year: put the renewal in the calendar.
EOF
