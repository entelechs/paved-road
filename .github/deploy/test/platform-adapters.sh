#!/usr/bin/env bash
# Runs the platform adapters (vercel as site and as source, cloudflare-pages, cloudflare-workers, render, fly) and
# vm-docker-tunnel (with ssh and sudo stubbed: the "VM" is a temporary folder) through a full cycle against
# stubs of npx, curl and docker: push, preview up and check, stage and check, promote, rollback, discard, cleanup,
# preview down. Proves the scripts' logic and that tokens stay out of command lines; the real platforms are tested
# once per provider through the checklists in infra/<target>/README.md.
#   .github/deploy/test/platform-adapters.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); R="$HERE/../run.sh"
S=$(mktemp -d); trap 'rm -rf "$S"' EXIT
mkdir -p "$S/bin" "$S/work/build/site" "$S/work/build/source" "$S/work/build/worker"; cd "$S/work"
echo '{"name":"site-worker","main":"index.js","no_bundle":true}' > build/worker/wrangler.json
echo '{"name":"app"}' > build/source/package.json
echo '<h1>hi</h1>' > build/site/index.html; echo '{"ok":true,"version":"abc1234"}' > build/site/version.json
cat > "$S/bin/npx" <<'STUB'
#!/usr/bin/env bash
shift; tool=$1; shift; echo "npx $tool $*" >> "$STUB_LOG"
case "$tool" in
  vercel@*) [ "$1" = deploy ] && echo "https://shop-$RANDOM.vercel.app" ;;
  wrangler@*) case "$1 $2" in
      "versions upload") a=$(sed -n 's/.*--preview-alias \([^ ]*\).*/\1/p' <<<"$*")
        echo "Worker Version ID: 11111111-2222-3333-4444-555555555555"
        echo "Version Preview URL: https://11111111-site-worker.acme.workers.dev"
        echo "Version Preview Alias URL: https://$a-site-worker.acme.workers.dev" ;;
      "deployments list") echo '[{"created_on":"2026-01-01T00:00:00Z","versions":[{"version_id":"v-old","percentage":100}]},{"created_on":"2026-01-02T00:00:00Z","versions":[{"version_id":"v-cur","percentage":100}]}]' ;;
      "versions deploy"|"rollback "*) : ;;
      *) echo "Deployment complete! Take a peek over at https://a1b2c3.shop.pages.dev" ;;
    esac ;;
esac; exit 0
STUB
cat > "$S/bin/curl" <<'STUB'
#!/usr/bin/env bash
echo "curl $*" >> "$STUB_LOG"; for a; do u=$a; done
case "$*" in *"-X DELETE"*dns_records/*) rm -f "$STUB_DIR/dns"; echo '{}'; exit 0;; *"-X POST"*dns_records) touch "$STUB_DIR/dns"; echo '{"result":{"id":"rec1"}}'; exit 0;; esac
case "$u" in
  *api.cloudflare.com/client/v4/accounts/*/access/apps*) echo '{"result":[{"type":"self_hosted","domain":"shop.example.com"},{"type":"self_hosted","domain":"x.example.com","destinations":[{"type":"public","uri":"pr-*.example.com"}]}],"result_info":{"total_pages":1}}';;
  *dns_records\?name=*) if [ -f "$STUB_DIR/dns" ]; then echo '{"result":[{"id":"rec1","content":"tun-1.cfargotunnel.com"}]}'; else echo '{"result":[]}'; fi;;
  *api.vercel.com/v9/projects/*) echo '{"targets":{"production":{"id":"dpl_cur"}}}';;
  *api.vercel.com/v6/deployments*) echo '{"deployments":[{"uid":"dpl_new","created":300,"meta":{}},{"uid":"dpl_cur","created":200,"meta":{"pr":"7"}},{"uid":"dpl_old","created":100,"meta":{"pr":"7"}}]}';;
  *api.vercel.com/v13/deployments/*) echo '{"id":"dpl_x"}';;
  *deployments\?env=production\&page=1*) echo '{"result":[{"id":"cf_cur"},{"id":"cf_old"}]}';;
  *deployments\?env=preview\&page=1*) echo '{"result":[{"id":"cf_rc","deployment_trigger":{"metadata":{"branch":"release-candidate"}}},{"id":"cf_p7","deployment_trigger":{"metadata":{"branch":"pr-7"}}}]}';;
  *deployments*) echo '{"result":[]}';;
  *pages/projects/shop) echo '{"result":{"subdomain":"shop.pages.dev"}}';;
  *api.render.com/v1/services/srv-1/deploys\?status=live*) echo '[{"deploy":{"id":"dep-cur"}}]';;
  *api.render.com/v1/services/srv-1/deploys\?limit*) echo '[{"deploy":{"id":"dep-cur","status":"live","image":{"ref":"a"}}},{"deploy":{"id":"dep-old","status":"deactivated","image":{"ref":"b"}}}]';;
  *api.render.com/v1/services/*/deploys/*) echo '{"status":"live"}';;
  *api.render.com/v1/services/srv-1/deploys) echo '{"id":"dep-new"}';;
  *api.render.com/v1/services/srv-1/preview) echo '{"service":{"id":"srv-pr"},"deployId":"dep-pr"}';;
  *api.render.com/v1/services\?name*) echo '[{"service":{"id":"srv-pr7","name":"app-pr-7"}}]';;
  *api.render.com/v1/services/srv-*) echo '{"serviceDetails":{"url":"https://app.onrender.com"}}';;
  *api.render.com/v1/services/srv-1/rollback) echo '{}';;
  *) echo '{"ok":true,"version":"abc1234"}';;
esac
STUB
cat > "$S/bin/docker" <<'STUB'
#!/usr/bin/env bash
echo "docker $*" >> "$STUB_LOG"
case "$1" in
  login) cat >/dev/null ;;
  image) t=$3; echo "${t%:*}@sha256:abc" ;;   # docker image inspect TAG --format ...
  inspect) echo true ;;                         # docker inspect -f {{.State.Running}} NAME
  exec) case "$*" in *wget*) echo '{"ok":true,"version":"abc1234"}' ;; esac ;;   # health from inside the network
  load) cat >/dev/null ;;
  run) shift; while [ "${1#-}" != "$1" ]; do case "$1" in -e|-v|-w) shift 2;; *) shift;; esac; done; shift   # skip the image
       case "$1 $2" in
         "releases --app") echo '[{"Status":"complete","ImageRef":"registry.fly.io/app@sha256:cur"},{"Status":"complete","ImageRef":"registry.fly.io/app@sha256:old"}]' ;;
         "apps list") echo '[{"Name":"app-pr-7"}]' ;;
       esac ;;
esac; exit 0
STUB
# ssh to the "VM": runs the remote script here, with the VM's folders moved into $VM and docker/sudo stubbed
cat > "$S/bin/ssh" <<'STUB'
#!/usr/bin/env bash
echo "ssh $*" >> "$STUB_LOG"
echo "ssh-env token=${TUNNEL_SERVICE_TOKEN_ID:+set}" >> "$STUB_LOG"
while [ $# -gt 0 ]; do case "$1" in -i|-o) shift 2;; *@*) shift; break;; *) shift;; esac; done
case "$1" in
  "bash -s --"*) sed -e "s#/var/lib/paved-road#$VM/state#g; s#/etc/paved-road#$VM/etc#g" | eval "$1" ;;
  *) eval "$1" ;;
esac
STUB
cat > "$S/bin/sudo" <<'STUB'
#!/usr/bin/env bash
echo "sudo $*" >> "$STUB_LOG"
STUB
chmod +x "$S/bin/"*
export PATH="$S/bin:$PATH" STUB_LOG="$S/log" VERSION=abc1234 PR=7 DEPLOY_TOKEN=secret-token PROTECTION_BYPASS_SECRET=bypass
o() { grep "^$1=" "$GITHUB_OUTPUT" | tail -1 | cut -d= -f2-; }
expect() { [ "$2" = "$3" ] || { echo "FAIL $1: expected '$3', got '$2'" >&2; exit 1; }; echo "  ok  $1"; }

export REGISTRY_PASSWORD=registry-secret
for run in vercel vercel:source cloudflare-pages cloudflare-workers render fly; do
  target=${run%%:*}; kind=${run#*:}; [ "$kind" = "$run" ] && kind=""
  export GITHUB_OUTPUT="$S/out-$run"; : > "$GITHUB_OUTPUT"; : > "$STUB_LOG"
  export VARS_JSON="{\"DEPLOY_TARGET\":\"$target\",\"DEPLOY_KIND\":\"$kind\",\"APP_NAME\":\"app\",\"VERCEL_ORG_ID\":\"team_1\",\"VERCEL_PROJECT_ID\":\"prj_1\",\"CLOUDFLARE_ACCOUNT_ID\":\"acc\",\"PAGES_PROJECT\":\"shop\",\"WORKER_NAME\":\"site-worker\",\"ACCESS_CLIENT_ID\":\"cid\",\"RENDER_SERVICE_ID\":\"srv-1\",\"REGISTRY_IMAGE\":\"ghcr.io/acme/app\",\"REGISTRY_USER\":\"bot\"}"
  echo "$run"
  "$R" push 2>/dev/null; export IMAGE; IMAGE=$(o image)
  "$R" preview_up >/dev/null 2>&1; URL=$(o url) "$R" check_preview >/dev/null 2>&1
  "$R" stage >/dev/null 2>&1; export CANDIDATE CANDIDATE_URL LIVE; CANDIDATE=$(o candidate); CANDIDATE_URL=$(o candidate_url); LIVE=$(o live)
  "$R" check_candidate >/dev/null 2>&1; "$R" promote >/dev/null 2>&1; "$R" rollback >/dev/null 2>&1
  "$R" discard >/dev/null 2>&1; "$R" cleanup >/dev/null 2>&1; "$R" preview_down >/dev/null 2>&1
  case $run in
    vercel:source) expect "push hands over the packed source" "$IMAGE" "$S/work/build/source" ;;
    vercel|cloudflare-pages) expect "push hands over the built folder" "$IMAGE" "$S/work/build/site" ;;
    cloudflare-workers) expect "push hands over the build with the site and the Worker" "$IMAGE" "$S/work/build" ;;
    render) expect "push returns the image by digest" "$IMAGE" "ghcr.io/acme/app@sha256:abc" ;;
    fly) expect "push returns the image by digest" "$IMAGE" "registry.fly.io/app@sha256:abc" ;;
  esac
  grep -v 'Authorization: Bearer' "$STUB_LOG" | grep -q -e secret-token -e registry-secret && { echo "FAIL a secret on a command line" >&2; exit 1; }
  echo "  ok  secrets only travel in the Authorization header, stdin or the environment"
  case $run in
    vercel:source)
      grep -q -- '--build-env APP_VERSION=abc1234' "$STUB_LOG" || { echo "FAIL Vercel builds the source with APP_VERSION" >&2; exit 1; }; echo "  ok  Vercel builds the source with APP_VERSION"
      grep 'vercel@' "$STUB_LOG" | grep -q -- '--prebuilt' && { echo "FAIL source mode must not use --prebuilt" >&2; exit 1; }
      echo "  ok  no --prebuilt in source mode" ;;
    render)
      expect "live before release" "$(o live)" dep-cur
      expect "candidate" "$(o candidate)" dep-new
      expect "rollback target" "$(o to)" dep-old
      expect "preview address" "$(grep '^url=' "$GITHUB_OUTPUT" | head -1 | cut -d= -f2-)" https://app.onrender.com
      grep -q 'DELETE.*v1/services/srv-pr7' "$STUB_LOG" || { echo "FAIL the PR's preview service removed" >&2; exit 1; }; echo "  ok  the PR's preview service removed" ;;
    fly)
      expect "live before release" "$(o live)" registry.fly.io/app@sha256:cur
      expect "rollback target" "$(o to)" registry.fly.io/app@sha256:old
      grep -q -- 'deploy --app app --image registry.fly.io/app@sha256:abc --strategy bluegreen' "$STUB_LOG" || { echo "FAIL release deploys the digest blue/green" >&2; exit 1; }; echo "  ok  release deploys the digest blue/green"
      grep -q -- 'apps destroy app-pr-7' "$STUB_LOG" || { echo "FAIL the PR's preview app removed" >&2; exit 1; }; echo "  ok  the PR's preview app removed" ;;
    vercel)
      expect "live before release" "$(o live)" dpl_cur
      expect "rollback target" "$(o to)" dpl_old
      grep 'deploy --prebuilt' "$STUB_LOG" | grep -q -- '--prod --skip-domain' || { echo "FAIL stage must skip the domain" >&2; exit 1; }
      echo "  ok  staged without the domain"
      grep -q 'x-vercel-protection-bypass: bypass' "$STUB_LOG" || { echo "FAIL checks pass the protection bypass" >&2; exit 1; }; echo "  ok  checks pass the protection bypass"
      expect "previews removed" "$(grep -c 'DELETE.*v13/deployments/dpl_\(cur\|old\)' "$STUB_LOG")" 2 ;;
    cloudflare-pages)
      expect "preview address" "$(o url)" https://pr-7.shop.pages.dev
      expect "candidate" "$(o candidate)" cf_rc
      expect "rollback target" "$(o to)" cf_old
      grep -q -- '--branch main' "$STUB_LOG" || { echo "FAIL promote deploys to the production branch" >&2; exit 1; }; echo "  ok  promote deploys to the production branch"
      grep -q 'CF-Access-Client-Secret: bypass' "$STUB_LOG" || { echo "FAIL checks pass the Access service token" >&2; exit 1; }; echo "  ok  checks pass the Access service token"
      grep -q 'DELETE.*deployments/cf_p7' "$STUB_LOG" || { echo "FAIL only this PR's preview removed" >&2; exit 1; }; echo "  ok  only this PR's preview removed" ;;
    cloudflare-workers)
      expect "preview address" "$(grep '^url=' "$GITHUB_OUTPUT" | head -1 | cut -d= -f2-)" https://pr-7-site-worker.acme.workers.dev
      expect "live before release" "$(o live)" v-cur
      expect "candidate" "$(o candidate)" 11111111-2222-3333-4444-555555555555
      expect "candidate address" "$(o candidate_url)" https://release-candidate-site-worker.acme.workers.dev
      expect "rollback target" "$(o to)" v-old
      grep 'versions upload' "$STUB_LOG" | grep -vq -- '--no-bundle' && { echo "FAIL uploads must use the bundle from the build job" >&2; exit 1; }
      echo "  ok  uploads only the bundle built without credentials (--no-bundle)"
      grep -q -- 'versions deploy 11111111-2222-3333-4444-555555555555@100%' "$STUB_LOG" || { echo "FAIL promote gives the checked version all traffic" >&2; exit 1; }; echo "  ok  promote gives the checked version all traffic"
      grep -q -- 'rollback v-old --name site-worker' "$STUB_LOG" || { echo "FAIL rollback goes to the previous version" >&2; exit 1; }; echo "  ok  rollback goes to the previous version"
      grep -q 'CF-Access-Client-Secret: bypass' "$STUB_LOG" || { echo "FAIL checks pass the Access service token" >&2; exit 1; }; echo "  ok  checks pass the Access service token" ;;
  esac
done
echo "vm-docker-tunnel"
export VM="$S/vm" STUB_DIR="$S" HOME="$S/home" GITHUB_OUTPUT="$S/out-tunnel"
mkdir -p "$VM/state" "$VM/etc/caddy/sites" "$HOME"; : > "$GITHUB_OUTPUT"; : > "$STUB_LOG"
export SSH_PRIVATE_KEY=ssh-key-secret CF_ACCESS_CLIENT_ID=cf-id CF_ACCESS_CLIENT_SECRET=cf-access-secret
export APP_JSON='{"name":"app","port":"8080","health":"/api/health","migrate":"npm run db:migrate","seed":"npm run db:seed"}'
tvars='"DEPLOY_TARGET":"vm-docker-tunnel","SSH_HOST":"ssh.example.com","SSH_KNOWN_HOSTS":"ssh.example.com ssh-ed25519 AAAA","PRODUCTION_HOST":"shop.example.com","CLOUDFLARE_ZONE_ID":"zone","CLOUDFLARE_ACCOUNT_ID":"acc","TUNNEL_ID":"tun-1"'
export VARS_JSON="{$tvars,\"PREVIEW_DOMAIN\":\"elsewhere.test\"}"
if "$R" preview_up >/dev/null 2>&1; then echo "FAIL a preview without an Access application must not start" >&2; exit 1; fi
grep -q 'POST.*dns_records' "$STUB_LOG" && { echo "FAIL no DNS record before Access is confirmed" >&2; exit 1; }
echo "  ok  no Access application for the preview host: refused, no DNS record (fail closed)"
export VARS_JSON="{$tvars,\"PREVIEW_DOMAIN\":\"example.com\"}"; : > "$STUB_LOG"
"$R" push 2>/dev/null; export IMAGE MIGRATE_IMAGE; IMAGE=$(o image); MIGRATE_IMAGE=$(o migrate_image)
expect "push streams the image to the VM" "$IMAGE" app:pr-7-abc1234
expect "and the migrate image" "$MIGRATE_IMAGE" app-migrate:pr-7-abc1234
"$R" preview_up >/dev/null 2>&1; expect "preview address (one level, under the Access wildcard)" "$(o url)" https://pr-7-app.example.com
grep -q 'sudo /usr/local/sbin/paved-road-db preview-create app 7' "$STUB_LOG" || { echo "FAIL the preview gets its own database" >&2; exit 1; }
grep -q 'docker run --rm --network paved-road.*app-migrate:pr-7-abc1234 sh -c npm run db:seed' "$STUB_LOG" || { echo "FAIL migrate and seed run with the migrate image" >&2; exit 1; }
echo "  ok  its own database, migrated and seeded with the migrate image"
grep -q 'reverse_proxy app-pr-7:8080' "$VM/etc/caddy/sites/app-pr-7.caddy" && grep -q 'http://pr-7-app.example.com' "$VM/etc/caddy/sites/app-pr-7.caddy" \
  || { echo "FAIL Caddy site of the preview" >&2; exit 1; }; echo "  ok  Caddy sends the preview host to its container"
first=$(grep -m1 'access/apps\|POST.*dns_records' "$STUB_LOG"); grep -q access/apps <<<"$first" || { echo "FAIL Access is checked before the DNS record" >&2; exit 1; }
grep -q '"proxied":true' "$STUB_LOG" && grep -q 'tun-1.cfargotunnel.com' "$STUB_LOG" || { echo "FAIL a proxied DNS record to the tunnel" >&2; exit 1; }
echo "  ok  Access checked first, then a proxied DNS record to the tunnel"
"$R" check_preview >/dev/null 2>&1 || { echo "FAIL preview check from inside the network" >&2; exit 1; }
grep -q 'docker exec paved-road-caddy wget -qO- -T 5 http://app-pr-7:8080/api/health' "$STUB_LOG" || { echo "FAIL checks go through the network, not past Access" >&2; exit 1; }
echo "  ok  checked from inside the network (no way past Access needed)"
unset PR
"$R" migrate >/dev/null 2>&1
grep -q 'docker run --rm --network paved-road --env-file .*/etc/app.env -e APP_ENV=production .* app-migrate:pr-7-abc1234 sh -c npm run db:migrate' "$STUB_LOG" 2>/dev/null \
  || grep -q 'docker run --rm --network paved-road -e APP_ENV=production -e APP_VERSION=abc1234 app-migrate:pr-7-abc1234 sh -c npm run db:migrate' "$STUB_LOG" \
  || { echo "FAIL migrate runs once with the migrate image" >&2; exit 1; }; echo "  ok  migrate runs once with the migrate image, before stage"
for round in 1 2; do
  : > "$GITHUB_OUTPUT"; "$R" stage >/dev/null 2>&1; export CANDIDATE LIVE; CANDIDATE=$(o candidate); LIVE=$(o live)
  "$R" check_candidate >/dev/null 2>&1; "$R" promote >/dev/null 2>&1
  [ $round = 1 ] && { expect "first release: blue, nothing live before" "$CANDIDATE/$LIVE" app-blue/; }
done
expect "second release: green next to live blue" "$CANDIDATE/$LIVE" app-green/app-blue
grep -q 'reverse_proxy app-green:8080' "$VM/etc/caddy/sites/app.caddy" || { echo "FAIL promote points Caddy at green" >&2; exit 1; }
grep -q 'docker exec paved-road-caddy caddy reload' "$STUB_LOG" || { echo "FAIL Caddy reloads" >&2; exit 1; }
echo "  ok  promote rewrites the app's Caddy site and reloads Caddy"
: > "$GITHUB_OUTPUT"; "$R" rollback >/dev/null 2>&1
expect "rollback goes back to the previous colour" "$(o from) → $(o to)" "app-green → app-blue"
grep -q 'reverse_proxy app-blue:8080' "$VM/etc/caddy/sites/app.caddy" || { echo "FAIL rollback points Caddy at blue" >&2; exit 1; }
CANDIDATE=app-blue "$R" discard >/dev/null 2>&1; grep -q 'rm -f app-blue' "$STUB_LOG" && { echo "FAIL discard must never remove the live colour" >&2; exit 1; }
echo "  ok  discard leaves the live colour alone"
"$R" cleanup >/dev/null 2>&1
export PR=7; "$R" preview_down >/dev/null 2>&1
grep -q 'sudo /usr/local/sbin/paved-road-db preview-drop app 7' "$STUB_LOG" && grep -q 'X DELETE.*dns_records/rec1' "$STUB_LOG" \
  || { echo "FAIL preview down drops its database and DNS record" >&2; exit 1; }
[ ! -e "$VM/etc/caddy/sites/app-pr-7.caddy" ] || { echo "FAIL preview site removed" >&2; exit 1; }
echo "  ok  preview down: container, site, database and DNS record gone"
VARS_JSON="{$tvars,\"RESTORE_DRILL_DATABASES\":\"app,app_staging\"}" "$R" restore_drill >/dev/null 2>&1
expect "restore drill runs the root-owned script per database" "$(grep -c 'sudo /usr/local/sbin/paved-road-restore-drill' "$STUB_LOG")" 2
grep -q 'ProxyCommand=docker run --rm -i -e TUNNEL_SERVICE_TOKEN_ID -e TUNNEL_SERVICE_TOKEN_SECRET cloudflare/cloudflared:2026.12.0 access ssh --hostname %h' "$STUB_LOG" \
  && grep -q 'ssh-env token=set' "$STUB_LOG" && grep -q 'deploy@ssh.example.com' "$STUB_LOG" || { echo "FAIL SSH only through Cloudflare Access" >&2; exit 1; }
echo "  ok  SSH only through cloudflared access ssh, service token in the environment"
grep -q -e secret-token -e cf-access-secret -e ssh-key-secret <<<"$(grep -v 'Authorization: Bearer' "$STUB_LOG")" && { echo "FAIL a secret on a command line" >&2; exit 1; }
echo "  ok  secrets only travel in the Authorization header, files or the environment"
unset APP_JSON IMAGE MIGRATE_IMAGE CANDIDATE LIVE

echo "apps.yml: the app's entry and its own variables"
export GITHUB_OUTPUT="$S/out-apps"; : > "$GITHUB_OUTPUT"
export VARS_JSON='{"DEPLOY_TARGET":"vercel","APP_NAME":"one","PRODUCTION_URL":"https://all.example","SHOP_PRODUCTION_URL":"https://shop.example","APP_PORT":"9000"}'
APP_JSON='{"name":"shop","port":"3000","health":"/api/health","kind":"site"}' bash -c '. "$1/../lib.sh"; echo "$APP $PORT $HEALTH_PATH $DEPLOY_KIND"; cmd_live_url' _ "$HERE" > "$S/apps.txt"
expect "name, port, health path and kind from apps.yml" "$(head -1 "$S/apps.txt")" "shop 3000 /api/health site"
expect "SHOP_PRODUCTION_URL wins over PRODUCTION_URL" "$(o url)" https://shop.example
APP_JSON='{"name":"fleet"}' bash -c '. "$1/../lib.sh"; echo "$APP $PORT $HEALTH_PATH"; cmd_live_url' _ "$HERE" > "$S/apps.txt"
expect "without its own values an app falls back to the shared ones" "$(head -1 "$S/apps.txt") $(o url)" "fleet 9000 /version.json https://all.example"
bash -c '. "$1/../lib.sh"; echo "$APP $PORT"' _ "$HERE" > "$S/apps.txt"
expect "without apps.yml: APP_NAME and APP_PORT, as before" "$(cat "$S/apps.txt")" "one 9000"
for bad in '{"name":"../x"}' '{"name":"a","port":"80;id"}' '{"name":"a","health":"/$(id)"}' '{"name":"a","kind":"vm"}'; do
  if APP_JSON=$bad bash -c '. "$1/../lib.sh"' _ "$HERE" 2>/dev/null; then echo "FAIL accepted $bad" >&2; exit 1; fi
done
echo "  ok  refuses unsafe app entries"
msg=$(APP_JSON='{"name":"shop","migrate":"x"}' bash -c '. "$1/../lib.sh"; cmd_migrate' _ "$HERE" 2>&1 || true)
grep -q 'cannot run the migrate command' <<<"$msg" || { echo "FAIL a target without migrate support says so" >&2; exit 1; }
echo "  ok  a target without migrate support says so"
echo "platform adapters: all good"
