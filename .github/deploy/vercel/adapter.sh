# Vercel, for static sites (kind: site, the default) and full apps (DEPLOY_KIND=source).
#   site     Vercel serves exactly the files build.sh built and the checks passed: they are wrapped in Vercel's Build
#            Output format and deployed with --prebuilt, so nothing is rebuilt on Vercel.
#   source   for apps with server code (Next.js API routes, server actions): the commit's files are uploaded and Vercel
#            builds them with the project's own environment variables, so no app secrets pass through GitHub. The app
#            gets APP_VERSION at build and run time and returns it on GET /health.
#   previews   one deployment per push, protected by Vercel Authentication (Deployment Protection)
#   release    a production deployment without the domain (--skip-domain), checked, then promoted: instant
#   rollback   `vercel rollback` to the previous production deployment, which Vercel keeps
# Variables: VERCEL_ORG_ID, VERCEL_PROJECT_ID. Secrets: DEPLOY_TOKEN (a Vercel token, scoped to the team),
# PROTECTION_BYPASS_SECRET (Protection Bypass for Automation, so the pipeline can check protected deployments).
# Set-up, including switching off Vercel's own Git deploys: infra/vercel/README.md.

VERCEL_CLI=vercel@69.2.0   # pinned; Dependabot does not see it, update it with the template
VERCEL_ORG_ID=$(need VERCEL_ORG_ID); export VERCEL_ORG_ID
VERCEL_PROJECT_ID=$(need VERCEL_PROJECT_ID); export VERCEL_PROJECT_ID
export VERCEL_TOKEN=${DEPLOY_TOKEN:-}   # the CLI reads it from the environment; never pass it as --token
[ -n "$VERCEL_TOKEN" ] || die "Set the secret DEPLOY_TOKEN to a Vercel token (infra/vercel/README.md)."
[ -z "${PROTECTION_BYPASS_SECRET:-}" ] || HEALTH_CURL_ARGS=(-H "x-vercel-protection-bypass: $PROTECTION_BYPASS_SECRET")

vc() { npx --yes "$VERCEL_CLI" "$@"; }
api() { # api METHOD PATH: Vercel REST API, scoped to the team
  local sep='?'; [[ $2 == *\?* ]] && sep='&'
  curl -fsS -X "$1" -H "Authorization: Bearer $VERCEL_TOKEN" "https://api.vercel.com$2${sep}teamId=$VERCEL_ORG_ID"
}
# prebuilt DIR → a temporary folder in Vercel's Build Output format around the site files
prebuilt() {
  local w; w=$(mktemp -d)
  mkdir -p "$w/.vercel/output"
  cp -R "$1" "$w/.vercel/output/static"
  echo '{"version":3}' > "$w/.vercel/output/config.json"
  printf '{"orgId":"%s","projectId":"%s"}\n' "$VERCEL_ORG_ID" "$VERCEL_PROJECT_ID" > "$w/.vercel/project.json"
  echo "$w"
}
KIND=$(DEPLOY_TARGET=vercel "$(dirname "${BASH_SOURCE[0]}")/../kind.sh")
# bundle DIR → a temporary folder Vercel can deploy: Build Output for a site, the source plus the project link otherwise
bundle() {
  if [ "$KIND" = site ]; then prebuilt "$1"; return; fi
  local w; w=$(mktemp -d)
  cp -R "$1/." "$w/"
  mkdir -p "$w/.vercel"
  printf '{"orgId":"%s","projectId":"%s"}\n' "$VERCEL_ORG_ID" "$VERCEL_PROJECT_ID" > "$w/.vercel/project.json"
  echo "$w"
}
# deploy_from DIR ARGS...: deploy, prebuilt for a site, built by Vercel for source; prints the deployment address
deploy_from() {
  local w; w=$(bundle "$1"); shift
  if [ "$KIND" = site ]; then vc deploy --prebuilt --cwd "$w" --yes --meta "version=$VERSION" "$@"
  else vc deploy --cwd "$w" --yes --meta "version=$VERSION" --build-env "APP_VERSION=$VERSION" --env "APP_VERSION=$VERSION" "$@"; fi
}
deployment_id() { api GET "/v13/deployments/${1#https://}" | jq -r .id; }
current_production() { api GET "/v9/projects/$VERCEL_PROJECT_ID" | jq -r '.targets.production.id // empty'; }

cmd_push() { # nothing to upload yet: the folder is deployed by preview_up or stage
  local d
  if [ "$KIND" = site ]; then
    d=${SITE_OUT:-build/site}; [ -f "$d/version.json" ] || die "No built site in $d (made by .github/deploy/build.sh)."
  else
    d=${SOURCE_OUT:-build/source}; [ -d "$d" ] || die "No packed source in $d (made by .github/deploy/build.sh)."
  fi
  out image "$(cd "$d" && pwd)"
}

cmd_preview_up() {
  local url
  url=$(deploy_from "${IMAGE:?}" --meta "pr=${PR:?}")
  log "preview: $url"
  out url "$url"
}

cmd_preview_down() {
  local ids id
  ids=$(api GET "/v6/deployments?projectId=$VERCEL_PROJECT_ID&limit=100" | jq -r --arg pr "${PR:?}" '.deployments[] | select(.meta.pr == $pr) | .uid')
  for id in $ids; do api DELETE "/v13/deployments/$id" >/dev/null && log "removed $id"; done
  [ -n "$ids" ] || log "no preview deployments for PR $PR"
}

cmd_stage() {
  local url live
  live=$(current_production)
  url=$(deploy_from "${IMAGE:?}" --prod --skip-domain)
  log "staged (no domain yet): $url"
  out live "$live"
  out candidate "$url"
  out candidate_url "$url"
}

cmd_promote() { vc promote "${CANDIDATE:?}" --yes --timeout 5m; }

cmd_discard() { local id; id=$(deployment_id "${CANDIDATE:?}"); api DELETE "/v13/deployments/$id" >/dev/null && log "removed $id"; }

cmd_rollback() {
  local current target=${TARGET:-}
  current=$(current_production)
  if [ -z "$target" ]; then
    # the newest ready production deployment older than the current one
    target=$(api GET "/v6/deployments?projectId=$VERCEL_PROJECT_ID&target=production&state=READY&limit=50" | jq -r --arg cur "$current" '
      (.deployments | map(select(.uid == $cur)) | .[0].created // 9e15) as $c
      | [.deployments[] | select(.uid != $cur and .created < $c)] | sort_by(-.created) | .[0].uid // empty')
    [ -n "$target" ] || die "No earlier production deployment to roll back to."
  fi
  vc rollback "$target" --yes --timeout 5m
  out from "$current"
  out to "$target"
}

cmd_cleanup() { log "Vercel keeps earlier deployments for rollback; its retention policy removes old ones."; }
