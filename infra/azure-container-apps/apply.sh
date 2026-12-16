#!/usr/bin/env bash
# Deploy the Azure infrastructure described in preview.bicep and prod.bicep, with the values in settings.env.
# Safe to run again: it changes only what differs from the files. Run as Owner of the subscription (it manages role
# assignments). The production app's image and traffic are not touched: the release workflow owns them.
#
#   WHAT_IF=1 ./infra/azure-container-apps/apply.sh      # show what would change, change nothing
#   ./infra/azure-container-apps/apply.sh                # apply
#   ONLY=preview|prod                                    # one resource group only
#
# In WHAT_IF mode it exits 3 when something would change (drift, or a change not applied yet), 0 when all matches.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
[ -f "$HERE/settings.env" ] || { echo "No settings.env: run setup.sh first, or copy settings.example.env." >&2; exit 1; }
# shellcheck source=/dev/null
. "$HERE/settings.env"
: "${APP_NAME:?}" "${GH_REPO:?}" "${ALERT_EMAIL:?}" "${BUDGET_START:?}"
LOCATION=${LOCATION:-westeurope}
RG_PROD=rg-$APP_NAME-prod
RG_PREV=rg-$APP_NAME-preview
WHAT_IF=${WHAT_IF:-0}
ONLY=${ONLY:-all}
drift=0

common=(appName="$APP_NAME" ghRepo="$GH_REPO" alertEmail="$ALERT_EMAIL" budgetStartDate="$BUDGET_START" location="$LOCATION")

# what-if, reduced to the changes that matter. Left out: the Log Analytics shared key (Azure never returns it, so it
# always looks changed) and values what-if cannot work out before deploying, which it shows as the template
# expression itself ("[reference(...)]", for example a role assignment's principalId).
whatif() { # whatif RESOURCE_GROUP NAME FILE PARAMS...
  local rg=$1 name=$2 file=$3; shift 3
  local json changes
  json=$(az deployment group what-if -g "$rg" -n "$name" -f "$file" -p "$@" --no-pretty-print -o json)
  changes=$(jq -r '
    .changes[]
    | select(.changeType != "NoChange" and .changeType != "Ignore")
    | select(.changeType != "Modify" or
        ([.delta[]? | .. | objects | select(has("path") and ((.children // []) | length) == 0)
          | select((.path | test("sharedKey")) | not)
          | select(((.after // "") | tostring | test("^\\[(reference|listKeys|list)\\(")) | not)] | length) > 0)
    | "\(.changeType)\t\(.resourceId | split("/providers/")[-1])"' <<<"$json")
  if [ -n "$changes" ]; then
    echo "$rg: would change"; printf '  %s\n' "$changes"; drift=1
    az deployment group what-if -g "$rg" -n "$name" -f "$file" -p "$@" --exclude-change-types NoChange Ignore >&2 || true
  else
    echo "$rg: matches the files"
  fi
}

deploy() { # deploy RESOURCE_GROUP NAME FILE PARAMS...
  local rg=$1 name=$2 file=$3; shift 3
  az deployment group create -g "$rg" -n "$name" -f "$file" -p "$@" -o none
  echo "$rg: deployed"
}

run() { if [ "$WHAT_IF" = 1 ]; then whatif "$@"; else deploy "$@"; fi; }

if [ "$WHAT_IF" != 1 ]; then
  az group create -n "$RG_PROD" -l "$LOCATION" -o none
  az group create -n "$RG_PREV" -l "$LOCATION" -o none
fi

if [ "$ONLY" != prod ]; then
  run "$RG_PREV" preview "$HERE/preview.bicep" "${common[@]}" \
    budget="${BUDGET_PREVIEW:-50}" logRetentionDays="${PREVIEW_LOG_RETENTION_DAYS:-30}"
fi

if [ "$ONLY" != preview ]; then
  # the preview identities get registry rights in production's registry; the drift check passes their ids as
  # variables, because the release identity cannot see the preview resource group
  PREVIEW_GH_PRINCIPAL_ID=${PREVIEW_GH_PRINCIPAL_ID:-$(az identity show -g "$RG_PREV" -n "id-$APP_NAME-gh-preview" --query principalId -o tsv)}
  PREVIEW_PULL_PRINCIPAL_ID=${PREVIEW_PULL_PRINCIPAL_ID:-$(az identity show -g "$RG_PREV" -n "id-$APP_NAME-pull-preview" --query principalId -o tsv)}
  exists=false
  az containerapp show -n "$APP_NAME" -g "$RG_PROD" --query id -o tsv >/dev/null 2>&1 && exists=true
  run "$RG_PROD" prod "$HERE/prod.bicep" "${common[@]}" \
    budget="${BUDGET_PROD:-200}" logRetentionDays="${LOG_RETENTION_DAYS:-90}" appExists="$exists" \
    previewGhPrincipalId="$PREVIEW_GH_PRINCIPAL_ID" previewPullPrincipalId="$PREVIEW_PULL_PRINCIPAL_ID"
fi

[ "$WHAT_IF" = 1 ] && [ "$drift" = 1 ] && exit 3
exit 0
