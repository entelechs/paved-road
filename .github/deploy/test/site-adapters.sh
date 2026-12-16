#!/usr/bin/env bash
# Runs the site adapters (vercel, cloudflare-pages) through a full cycle against stubs of npx and curl: preview up and
# check, stage and check, promote, rollback, discard, cleanup, preview down. Proves the scripts' logic; the real
# platforms are tested once per provider through the checklist in ../README.md.
#   .github/deploy/test/site-adapters.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); R="$HERE/../run.sh"
S=$(mktemp -d); trap 'rm -rf "$S"' EXIT
mkdir -p "$S/bin" "$S/work/build/site"; cd "$S/work"
echo '<h1>hi</h1>' > build/site/index.html; echo '{"ok":true,"version":"abc1234"}' > build/site/version.json
cat > "$S/bin/npx" <<'STUB'
#!/usr/bin/env bash
shift; tool=$1; shift; echo "npx $tool $*" >> "$STUB_LOG"
case "$tool" in
  vercel@*) [ "$1" = deploy ] && echo "https://shop-$RANDOM.vercel.app" ;;
  wrangler@*) echo "Deployment complete! Take a peek over at https://a1b2c3.shop.pages.dev" ;;
esac; exit 0
STUB
cat > "$S/bin/curl" <<'STUB'
#!/usr/bin/env bash
echo "curl $*" >> "$STUB_LOG"; for a; do u=$a; done
case "$u" in
  *api.vercel.com/v9/projects/*) echo '{"targets":{"production":{"id":"dpl_cur"}}}';;
  *api.vercel.com/v6/deployments*) echo '{"deployments":[{"uid":"dpl_new","created":300,"meta":{}},{"uid":"dpl_cur","created":200,"meta":{"pr":"7"}},{"uid":"dpl_old","created":100,"meta":{"pr":"7"}}]}';;
  *api.vercel.com/v13/deployments/*) echo '{"id":"dpl_x"}';;
  *deployments\?env=production\&page=1*) echo '{"result":[{"id":"cf_cur"},{"id":"cf_old"}]}';;
  *deployments\?env=preview\&page=1*) echo '{"result":[{"id":"cf_rc","deployment_trigger":{"metadata":{"branch":"release-candidate"}}},{"id":"cf_p7","deployment_trigger":{"metadata":{"branch":"pr-7"}}}]}';;
  *deployments*) echo '{"result":[]}';;
  *pages/projects/shop) echo '{"result":{"subdomain":"shop.pages.dev"}}';;
  *) echo '{"ok":true,"version":"abc1234"}';;
esac
STUB
chmod +x "$S/bin/"*
export PATH="$S/bin:$PATH" STUB_LOG="$S/log" VERSION=abc1234 PR=7 DEPLOY_TOKEN=secret-token PROTECTION_BYPASS_SECRET=bypass
o() { grep "^$1=" "$GITHUB_OUTPUT" | tail -1 | cut -d= -f2-; }
expect() { [ "$2" = "$3" ] || { echo "FAIL $1: expected '$3', got '$2'" >&2; exit 1; }; echo "  ok  $1"; }

for target in vercel cloudflare-pages; do
  export GITHUB_OUTPUT="$S/out-$target"; : > "$GITHUB_OUTPUT"; : > "$STUB_LOG"
  export VARS_JSON="{\"DEPLOY_TARGET\":\"$target\",\"VERCEL_ORG_ID\":\"team_1\",\"VERCEL_PROJECT_ID\":\"prj_1\",\"CLOUDFLARE_ACCOUNT_ID\":\"acc\",\"PAGES_PROJECT\":\"shop\",\"ACCESS_CLIENT_ID\":\"cid\"}"
  echo "$target"
  "$R" push 2>/dev/null; export IMAGE; IMAGE=$(o image)
  "$R" preview_up >/dev/null 2>&1; URL=$(o url) "$R" check_preview >/dev/null 2>&1
  "$R" stage >/dev/null 2>&1; export CANDIDATE CANDIDATE_URL; CANDIDATE=$(o candidate); CANDIDATE_URL=$(o candidate_url)
  "$R" check_candidate >/dev/null 2>&1; "$R" promote >/dev/null 2>&1; "$R" rollback >/dev/null 2>&1
  "$R" discard >/dev/null 2>&1; "$R" cleanup >/dev/null 2>&1; "$R" preview_down >/dev/null 2>&1
  expect "push hands over the built folder" "$IMAGE" "$S/work/build/site"
  grep -v 'Authorization: Bearer' "$STUB_LOG" | grep -q secret-token && { echo "FAIL token outside the auth header" >&2; exit 1; }
  echo "  ok  the token only travels in the Authorization header or the environment"
  case $target in
    vercel)
      expect "live before release" "$(o live)" dpl_cur
      expect "rollback target" "$(o to)" dpl_old
      grep -q 'deploy --prebuilt --prod --skip-domain' "$STUB_LOG" && echo "  ok  staged without the domain"
      grep -q 'x-vercel-protection-bypass: bypass' "$STUB_LOG" && echo "  ok  checks pass the protection bypass"
      expect "previews removed" "$(grep -c 'DELETE.*v13/deployments/dpl_\(cur\|old\)' "$STUB_LOG")" 2 ;;
    cloudflare-pages)
      expect "preview address" "$(o url)" https://pr-7.shop.pages.dev
      expect "candidate" "$(o candidate)" cf_rc
      expect "rollback target" "$(o to)" cf_old
      grep -q -- '--branch main' "$STUB_LOG" && echo "  ok  promote deploys to the production branch"
      grep -q 'CF-Access-Client-Secret: bypass' "$STUB_LOG" && echo "  ok  checks pass the Access service token"
      grep -q 'DELETE.*deployments/cf_p7' "$STUB_LOG" && echo "  ok  only this PR's preview removed" ;;
  esac
done
echo "site adapters: all good"
