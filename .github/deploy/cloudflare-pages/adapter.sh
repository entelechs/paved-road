# Cloudflare Pages, for static sites (kind: site). Deploys the files build.sh built with `wrangler pages deploy`.
#   previews   a branch deployment per pull request (pr-<n>.<project>.pages.dev), behind Cloudflare Access
#   release    first deployed to a preview branch and checked there; then the same files go to the production branch
#   rollback   Cloudflare's rollback to the previous production deployment, which it keeps
# Variables: CLOUDFLARE_ACCOUNT_ID, PAGES_PROJECT, optional PAGES_PRODUCTION_BRANCH (default main) and ACCESS_CLIENT_ID.
# Secrets: DEPLOY_TOKEN (an API token with Cloudflare Pages: Edit), PROTECTION_BYPASS_SECRET (the Access service token's
# secret, so the pipeline can check protected previews). Set-up: infra/cloudflare-pages/README.md.

WRANGLER=wrangler@4.174.0   # pinned; update it with the template
CLOUDFLARE_ACCOUNT_ID=$(need CLOUDFLARE_ACCOUNT_ID); export CLOUDFLARE_ACCOUNT_ID
PAGES_PROJECT=$(need PAGES_PROJECT)
export CLOUDFLARE_API_TOKEN=${DEPLOY_TOKEN:-}
[ -n "$CLOUDFLARE_API_TOKEN" ] || die "Set the secret DEPLOY_TOKEN to a Cloudflare API token (infra/cloudflare-pages/README.md)."
if [ -n "${PROTECTION_BYPASS_SECRET:-}" ] && [ -n "$(var ACCESS_CLIENT_ID)" ]; then
  HEALTH_CURL_ARGS=(-H "CF-Access-Client-Id: $(var ACCESS_CLIENT_ID)" -H "CF-Access-Client-Secret: $PROTECTION_BYPASS_SECRET")
fi
CANDIDATE_BRANCH=release-candidate

wr() { npx --yes "$WRANGLER" "$@"; }
api() { # api METHOD PATH: the Pages project's REST API
  curl -fsS -X "$1" -H "Authorization: Bearer $CLOUDFLARE_API_TOKEN" \
    "https://api.cloudflare.com/client/v4/accounts/$CLOUDFLARE_ACCOUNT_ID/pages/projects/$PAGES_PROJECT$2"
}
subdomain() { api GET "" | jq -r .result.subdomain; }   # <project>.pages.dev, or with a suffix if the name was taken
# deploy DIR BRANCH → the deployment's own address
deploy() {
  local log_file; log_file=$(mktemp)
  wr pages deploy "$1" --project-name "$PAGES_PROJECT" --branch "$2" \
    ${SHA:+--commit-hash "$SHA"} --commit-message "paved road $VERSION" --commit-dirty=true 2>&1 | tee "$log_file" >&2
  grep -oE 'https://[a-z0-9.-]+\.pages\.dev' "$log_file" | tail -1
}
deployments() { # deployments ENV → JSON lines, newest first, up to 10 pages
  local p
  for p in 1 2 3 4 5 6 7 8 9 10; do
    r=$(api GET "/deployments?env=$1&page=$p&per_page=25" | jq -c '.result[]')
    [ -n "$r" ] || break
    echo "$r"
  done
}

cmd_push() {
  local d=${SITE_OUT:-build/site}
  [ -f "$d/version.json" ] || die "No built site in $d (made by .github/deploy/build.sh)."
  out image "$(cd "$d" && pwd)"
}

cmd_preview_up() {
  deploy "${IMAGE:?}" "pr-${PR:?}" >/dev/null
  out url "https://pr-$PR.$(subdomain)"
}

cmd_preview_down() {
  local ids id
  ids=$(deployments preview | jq -r --arg b "pr-${PR:?}" 'select(.deployment_trigger.metadata.branch == $b) | .id')
  for id in $ids; do api DELETE "/deployments/$id?force=true" >/dev/null && log "removed $id"; done
  [ -n "$ids" ] || log "no preview deployments for PR $PR"
}

cmd_stage() {
  local live url cand
  live=$(deployments production | head -1 | jq -r '.id // empty')
  url=$(deploy "${IMAGE:?}" "$CANDIDATE_BRANCH")
  cand=$(deployments preview | jq -r --arg b "$CANDIDATE_BRANCH" 'select(.deployment_trigger.metadata.branch == $b) | .id' | head -1)
  out live "$live"
  out candidate "$cand"
  out candidate_url "$url"
}

cmd_promote() {
  # Pages has no "promote this preview": the checked files are deployed to the production branch. Files are stored by
  # content hash, so these are the same bytes the candidate served.
  deploy "${IMAGE:?promote needs IMAGE, the site folder}" "$(var PAGES_PRODUCTION_BRANCH main)" >/dev/null
}

cmd_discard() { api DELETE "/deployments/${CANDIDATE:?}?force=true" >/dev/null && log "removed $CANDIDATE"; }

cmd_rollback() {
  local current target=${TARGET:-}
  current=$(deployments production | head -1 | jq -r .id)
  [ -n "$target" ] || target=$(deployments production | sed -n 2p | jq -r '.id // empty')
  [ -n "$target" ] || die "No earlier production deployment to roll back to."
  api POST "/deployments/$target/rollback" >/dev/null
  log "production is back on $target"
  out from "$current"
  out to "$target"
}

cmd_cleanup() {
  [ -z "${CANDIDATE:-}" ] || api DELETE "/deployments/$CANDIDATE?force=true" >/dev/null || true
  log "Cloudflare keeps earlier production deployments for rollback."
}
