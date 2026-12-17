# Cloudflare Workers with static assets (kind: site): a website plus a small server part in the same Worker, such as a
# contact form, redirects or security headers. build.sh builds the files into build/site and bundles the Worker into
# build/worker, in the job without credentials; this adapter only uploads that bundle (--no-bundle).
#   previews   a Worker version per pull request with the alias pr-<n> (pr-<n>-<worker>.<subdomain>.workers.dev),
#              behind Cloudflare Access; it gets no production traffic
#   release    a new version with the alias release-candidate, checked on its own address, then given 100% of traffic
#   rollback   Cloudflare's rollback to an earlier version, which it keeps
# A version uses the Worker's live bindings and secrets (KV, email, API keys), also as a preview: a form sent on a
# preview is real. Variables: CLOUDFLARE_ACCOUNT_ID, WORKER_NAME, optional ACCESS_CLIENT_ID.
# Secrets: DEPLOY_TOKEN (an API token with Workers Scripts: Edit), PROTECTION_BYPASS_SECRET (the Access service token's
# secret, so the pipeline can check protected previews). Set-up: infra/cloudflare-workers/README.md.

WRANGLER=wrangler@4.174.0   # pinned; update it with the template (and in build.sh)
CLOUDFLARE_ACCOUNT_ID=$(need CLOUDFLARE_ACCOUNT_ID); export CLOUDFLARE_ACCOUNT_ID
WORKER_NAME=$(need WORKER_NAME)
export CLOUDFLARE_API_TOKEN=${DEPLOY_TOKEN:-}
[ -n "$CLOUDFLARE_API_TOKEN" ] || die "Set the secret DEPLOY_TOKEN to a Cloudflare API token (infra/cloudflare-workers/README.md)."
if [ -n "${PROTECTION_BYPASS_SECRET:-}" ] && [ -n "$(var ACCESS_CLIENT_ID)" ]; then
  HEALTH_CURL_ARGS=(-H "CF-Access-Client-Id: $(var ACCESS_CLIENT_ID)" -H "CF-Access-Client-Secret: $PROTECTION_BYPASS_SECRET")
fi

wr() { npx --yes "$WRANGLER" "$@"; }
# commands that only need the Worker's name (rollback runs without a build)
name_config() { local f; f=$(mktemp -d)/wrangler.json; jq -n --arg n "$WORKER_NAME" '{name: $n}' > "$f"; echo "$f"; }
bundle_config() {
  local f=${IMAGE:?}/worker/wrangler.json
  [ -f "$f" ] || die "No Worker bundle in $IMAGE/worker (made by .github/deploy/build.sh)."
  [ "$(jq -r .name "$f")" = "$WORKER_NAME" ] || die "The bundle is for the Worker '$(jq -r .name "$f")', WORKER_NAME is '$WORKER_NAME'."
  echo "$f"
}
# upload ALIAS → "version-id alias-url": a new version that gets no traffic until it is deployed
upload() {
  local log_file id url; log_file=$(mktemp)
  wr versions upload -c "$(bundle_config)" --no-bundle --preview-alias "$1" \
    --tag "${VERSION:-unknown}" --message "paved road ${VERSION:-unknown}" 2>&1 | tee "$log_file" >&2
  id=$(grep -oE 'Version ID: *[0-9a-f-]{36}' "$log_file" | grep -oE '[0-9a-f-]{36}' | tail -1)
  url=$(grep -i 'alias' "$log_file" | grep -oE 'https://[a-z0-9.-]+\.workers\.dev' | tail -1)
  [ -n "$id" ] || die "Cloudflare did not report a version id."
  [ -n "$url" ] || die "No preview address: turn on preview URLs for $WORKER_NAME (infra/cloudflare-workers/README.md)."
  echo "$id $url"
}
# deployments → one line per deployment, newest first: the version with the most traffic
deployments() {
  wr deployments list -c "$(name_config)" --json 2>/dev/null \
    | jq -r 'sort_by(.created_on) | reverse | .[] | (.versions | max_by(.percentage) | .version_id)'
}

cmd_push() {
  local d=${SITE_OUT:-build/site}
  [ -f "$d/version.json" ] || die "No built site in $d (made by .github/deploy/build.sh)."
  [ -f "$d/../worker/wrangler.json" ] || die "No Worker bundle next to $d (made by .github/deploy/build.sh)."
  out image "$(cd "$d/.." && pwd)"
}

cmd_preview_up() {
  local r; r=$(upload "pr-${PR:?}")
  out url "${r#* }"
}

cmd_preview_down() {
  # A version without traffic costs nothing. The alias pr-<n> stays until a new version takes the same name,
  # still behind Cloudflare Access.
  log "Preview pr-${PR:?} gets no traffic; Cloudflare keeps the version, behind Access."
}

cmd_stage() {
  local live r
  live=$(deployments | head -1)
  r=$(upload release-candidate)
  out live "$live"
  out candidate "${r%% *}"
  out candidate_url "${r#* }"
}

cmd_promote() {
  wr versions deploy "${CANDIDATE:?}@100%" -c "$(name_config)" -y --message "paved road ${VERSION:-release}"
}

cmd_discard() { log "Version ${CANDIDATE:-?} was never deployed and gets no traffic."; }

cmd_rollback() {
  local current target=${TARGET:-}
  current=$(deployments | head -1)
  [ -n "$target" ] || target=$(deployments | awk -v c="$current" '$0 != c' | head -1)
  [ -n "$target" ] || die "No earlier version to roll back to."
  wr rollback "$target" --name "$WORKER_NAME" -y --message "paved road rollback"
  log "production is back on $target"
  out from "$current"
  out to "$target"
}

cmd_cleanup() { log "Cloudflare keeps earlier versions for rollback."; }
