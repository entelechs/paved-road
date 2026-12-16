#!/usr/bin/env bash
# One-time Google Cloud set-up for DEPLOY_TARGET=google-cloud-run. Preview and production in separate projects
# (recommended: a preview credential then cannot touch production at all); the same project for both also works.
# Run as Owner of both projects. Read it first.
#
#   GH_REPO=<org>/<repo> APP_NAME=shop PROJECT_PROD=acme-shop PROJECT_PREVIEW=acme-shop-preview \
#   REGION=europe-west4 PREVIEW_ACCESS_MEMBERS=group:previews@acme.com ./infra/google-cloud-run/setup.sh
#
# Per project: APIs, an Artifact Registry repository, a Workload Identity pool trusting only this GitHub repository,
# a deploy service account trusted only for its GitHub environment, and a runtime service account without roles.
# With BILLING_ACCOUNT=<id> (and BUDGET=<amount in the billing currency>): a monthly budget per project.
set -euo pipefail

: "${GH_REPO:?}" "${APP_NAME:?}" "${PROJECT_PROD:?}"
PROJECT_PREVIEW=${PROJECT_PREVIEW:-$PROJECT_PROD}
REGION=${REGION:-europe-west4}
PORT=${PORT:-8080}
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
say "Repo $GH_REPO, app $APP_NAME, production $PROJECT_PROD, previews $PROJECT_PREVIEW, region $REGION"
read -r -p "Continue? [y/N] " ok; [ "$ok" = y ] || exit 1

# setup_project PROJECT GITHUB_ENVIRONMENT → prints "provider sa runtime"
setup_project() {
  local p=$1 env=$2 num sa runtime pool=github
  num=$(gcloud projects describe "$p" --format='value(projectNumber)')
  gcloud services enable run.googleapis.com artifactregistry.googleapis.com iam.googleapis.com \
    iamcredentials.googleapis.com iap.googleapis.com --project "$p" >&2
  gcloud artifacts repositories describe containers --location "$REGION" --project "$p" >/dev/null 2>&1 || \
    gcloud artifacts repositories create containers --repository-format docker --location "$REGION" --project "$p" >&2

  gcloud iam workload-identity-pools describe "$pool" --location global --project "$p" >/dev/null 2>&1 || \
    gcloud iam workload-identity-pools create "$pool" --location global --project "$p" --display-name GitHub >&2
  gcloud iam workload-identity-pools providers describe github --workload-identity-pool "$pool" --location global --project "$p" >/dev/null 2>&1 || \
    gcloud iam workload-identity-pools providers create-oidc github --workload-identity-pool "$pool" --location global \
      --project "$p" --issuer-uri https://token.actions.githubusercontent.com \
      --attribute-mapping 'google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.environment=assertion.environment' \
      --attribute-condition "assertion.repository == '$GH_REPO'" >&2

  sa="gh-deploy-$env@$p.iam.gserviceaccount.com"
  runtime="$APP_NAME-runtime@$p.iam.gserviceaccount.com"
  gcloud iam service-accounts describe "$sa" --project "$p" >/dev/null 2>&1 || \
    gcloud iam service-accounts create "gh-deploy-$env" --project "$p" --display-name "GitHub deploy ($env)" >&2
  gcloud iam service-accounts describe "$runtime" --project "$p" >/dev/null 2>&1 || \
    gcloud iam service-accounts create "$APP_NAME-runtime" --project "$p" --display-name "$APP_NAME runtime" >&2
  # only workflow runs of this repository in this GitHub environment may act as the deploy account
  gcloud iam service-accounts add-iam-policy-binding "$sa" --project "$p" --role roles/iam.workloadIdentityUser \
    --member "principalSet://iam.googleapis.com/projects/$num/locations/global/workloadIdentityPools/$pool/attribute.environment/$env" >/dev/null
  local r
  for r in roles/run.admin roles/artifactregistry.repoAdmin; do
    gcloud projects add-iam-policy-binding "$p" --member "serviceAccount:$sa" --role "$r" --condition=None >/dev/null
  done
  [ "$env" = preview ] && gcloud projects add-iam-policy-binding "$p" --member "serviceAccount:$sa" \
    --role roles/iap.admin --condition=None >/dev/null
  gcloud iam service-accounts add-iam-policy-binding "$runtime" --project "$p" \
    --member "serviceAccount:$sa" --role roles/iam.serviceAccountUser >/dev/null
  echo "projects/$num/locations/global/workloadIdentityPools/$pool/providers/github $sa $runtime"
}

say "1. Preview project"
read -r PREV_PROVIDER PREV_SA PREV_RUNTIME <<<"$(setup_project "$PROJECT_PREVIEW" preview)"
say "2. Production project"
read -r PROD_PROVIDER PROD_SA PROD_RUNTIME <<<"$(setup_project "$PROJECT_PROD" production)"

[ -n "${PREV_SA:-}" ] && [ -n "${PROD_SA:-}" ] || { echo "Project set-up failed, see above." >&2; exit 1; }

say "3. Production service (placeholder until the first release; public, the app does its own sign-in)"
gcloud run deploy "$APP_NAME" --project "$PROJECT_PROD" --region "$REGION" --quiet \
  --image us-docker.pkg.dev/cloudrun/container/hello --service-account "$PROD_RUNTIME" --allow-unauthenticated >/dev/null
FIRST=$(gcloud run services describe "$APP_NAME" --project "$PROJECT_PROD" --region "$REGION" --format='value(status.latestReadyRevisionName)')
gcloud run services update-traffic "$APP_NAME" --project "$PROJECT_PROD" --region "$REGION" --to-revisions "$FIRST=100" >/dev/null
PROD_URL=$(gcloud run services describe "$APP_NAME" --project "$PROJECT_PROD" --region "$REGION" --format='value(status.url)')

if [ -n "${BILLING_ACCOUNT:-}" ]; then
  say "4. Monthly budgets (mail to the billing admins at 80% and 100%)"
  gcloud services enable billingbudgets.googleapis.com --project "$PROJECT_PROD" >&2
  for p in $(printf '%s\n' "$PROJECT_PROD" "$PROJECT_PREVIEW" | sort -u); do
    gcloud billing budgets create --billing-account "$BILLING_ACCOUNT" --billing-project "$PROJECT_PROD" \
      --display-name "budget-$p" --budget-amount "${BUDGET:-200}" --filter-projects "projects/$p" \
      --threshold-rule percent=0.8 --threshold-rule percent=1.0 >/dev/null \
      || echo "  warning: budget for $p not created (needs Billing Account Costs Manager); add it by hand" >&2
  done
else
  say "4. Budgets skipped: set BILLING_ACCOUNT (and BUDGET) to create them"
fi

say "Done. GitHub variables for $GH_REPO (no secrets needed)"
REPO_VARS=("DEPLOY_TARGET=google-cloud-run" "APP_NAME=$APP_NAME" "APP_PORT=$PORT" "GCP_REGION=$REGION" "GCP_ARTIFACT_REPO=containers")
PREVIEW_VARS=("GCP_PROJECT=$PROJECT_PREVIEW" "GCP_WIF_PROVIDER=$PREV_PROVIDER" "GCP_SERVICE_ACCOUNT=$PREV_SA" \
  "RUNTIME_SERVICE_ACCOUNT=$PREV_RUNTIME" "PREVIEW_ACCESS_MEMBERS=${PREVIEW_ACCESS_MEMBERS:-group:CHANGE-ME@example.com}")
PROD_VARS=("GCP_PROJECT=$PROJECT_PROD" "GCP_WIF_PROVIDER=$PROD_PROVIDER" "GCP_SERVICE_ACCOUNT=$PROD_SA" "RUNTIME_SERVICE_ACCOUNT=$PROD_RUNTIME")
if [ "${SET_GH_VARS:-0}" = 1 ]; then
  for kv in "${REPO_VARS[@]}";    do gh variable set "${kv%%=*}" --repo "$GH_REPO" --body "${kv#*=}"; done
  for kv in "${PREVIEW_VARS[@]}"; do gh variable set "${kv%%=*}" --repo "$GH_REPO" --env preview --body "${kv#*=}"; done
  for kv in "${PROD_VARS[@]}";    do gh variable set "${kv%%=*}" --repo "$GH_REPO" --env production --body "${kv#*=}"; done
else
  printf 'Repository variables:\n';               printf '  %s\n' "${REPO_VARS[@]}"
  printf 'Environment "preview" variables:\n';    printf '  %s\n' "${PREVIEW_VARS[@]}"
  printf 'Environment "production" variables:\n'; printf '  %s\n' "${PROD_VARS[@]}"
fi
echo
echo "Still by hand: the OAuth consent screen for IAP in $PROJECT_PREVIEW (internal), and PRODUCTION_URL once live (now $PROD_URL)."
