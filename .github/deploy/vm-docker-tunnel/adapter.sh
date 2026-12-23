# Adapter: a Linux VM with Docker and NO open ports. Everything comes in through a Cloudflare Tunnel: people through
# Cloudflare Access (company sign-in), the deploy through SSH behind Access with a service token.
# Set-up: infra/vm-docker-tunnel/README.md and bootstrap.sh.
#
# On the VM, in one private Docker network: cloudflared (the only way in), Caddy (sends each host name to the right
# container), the apps as <app>-blue and <app>-green, previews as <app>-pr-<n>, and optionally one shared Postgres.
#   release   the new version starts in the idle colour, without traffic, and is checked from inside the network;
#             promote rewrites the app's Caddy site and reloads Caddy (no dropped requests); the old colour keeps
#             running, so rollback is a Caddy reload
#   migrate   apps.yml `migrate`: once, with the new image, against the app's database, before stage. Both colours use
#             the same database, so migrations must be additive: the Database changes check (db-guard) is required
#   previews  pr-<n>-<app>.<PREVIEW_DOMAIN>: a DNS record to the tunnel, only after the adapter has seen a Cloudflare
#             Access application that covers the name (fail closed). With a database: its own <app>_pr_<n>, migrated
#             and seeded, dropped again when the pull request closes
#
# Variables (per GitHub environment; with apps.yml per app as <APP>_<NAME>):
#   SSH_HOST          the SSH host name behind Access, e.g. ssh.example.com; SSH_USER (default deploy)
#   SSH_KNOWN_HOSTS   the VM's host key, as "<SSH_HOST> ssh-ed25519 AAAA..."
#   PRODUCTION_HOST   e.g. shop.example.com (a public hostname of the tunnel, behind Access)
#   PREVIEW_DOMAIN    e.g. example.com: previews on pr-<n>-<app>.example.com (one level, so the free certificate fits)
#   CLOUDFLARE_ZONE_ID, CLOUDFLARE_ACCOUNT_ID, TUNNEL_ID   for the preview DNS records and the Access check
#   PREVIEW_DB        true/false: a database per preview (default: true when the app has `migrate` or `seed`)
#   APP_VOLUMES       named volumes for production, e.g. "shop-uploads:/data/uploads" (previews get throwaway ones)
#   CLOUDFLARED_IMAGE (default cloudflare/cloudflared:2026.12.0), DOCKER_NETWORK (paved-road),
#   CADDY_CONTAINER (paved-road-caddy), REGISTRY_IMAGE + REGISTRY_USER (optional: push and pull instead of streaming)
# Secrets: SSH_PRIVATE_KEY, CF_ACCESS_CLIENT_ID + CF_ACCESS_CLIENT_SECRET (the Access service token for SSH),
#   DEPLOY_TOKEN (Cloudflare API token: Zone DNS Edit + Access: Apps and Policies Read; previews only),
#   REGISTRY_PASSWORD (only with REGISTRY_IMAGE)
# App settings and secrets live on the VM: /etc/paved-road/<app>.env (production) and <app>.preview.env.

# shellcheck source=../ssh.sh
source "$(dirname "${BASH_SOURCE[0]}")/../ssh.sh"   # _ssh_setup, remote, remote_in

NET=$(var DOCKER_NETWORK paved-road)
CADDY=$(var CADDY_CONTAINER paved-road-caddy)
[[ "$NET$CADDY" =~ ^[A-Za-z0-9_.-]+$ ]] || die "DOCKER_NETWORK and CADDY_CONTAINER: letters, digits, dots, dashes only."

# SSH only through Cloudflare Access: cloudflared (pinned image) is the ProxyCommand and reads the service token from
# its environment, never from the command line.
_tunnel_ssh() {
  [ -n "${_TUNNEL_READY:-}" ] && return
  [ -n "${CF_ACCESS_CLIENT_ID:-}" ] && [ -n "${CF_ACCESS_CLIENT_SECRET:-}" ] \
    || die "Set the secrets CF_ACCESS_CLIENT_ID and CF_ACCESS_CLIENT_SECRET (the Access service token for SSH, infra/vm-docker-tunnel/README.md)."
  export TUNNEL_SERVICE_TOKEN_ID=$CF_ACCESS_CLIENT_ID TUNNEL_SERVICE_TOKEN_SECRET=$CF_ACCESS_CLIENT_SECRET
  local img; img=$(var CLOUDFLARED_IMAGE cloudflare/cloudflared:2026.12.0)
  [[ "$img" =~ ^[A-Za-z0-9./:@_-]+$ ]] || die "CLOUDFLARED_IMAGE is not an image reference."
  # shellcheck disable=SC2034 # both are read by ssh.sh
  SSH_PROXY_COMMAND="docker run --rm -i -e TUNNEL_SERVICE_TOKEN_ID -e TUNNEL_SERVICE_TOKEN_SECRET $img access ssh --hostname %h"
  # shellcheck disable=SC2034 # read by ssh.sh
  SSH_MULTIPLEX=1
  _TUNNEL_READY=1
}
tremote() { _tunnel_ssh; remote "$@"; }

# Shared remote functions. Everything the VM needs comes in as arguments.
# The remote script arrives on stdin (bash -s): every command in it that could read stdin (sudo helpers that run
# `docker exec -i ... psql`, docker run) gets </dev/null, or it swallows the rest of the script and bash ends with 0.
read -r -d '' REMOTE_LIB <<'SH' || true
P=/var/lib/paved-road E=/etc/paved-road
reload_caddy() { docker exec "$1" caddy reload --config /etc/caddy/Caddyfile >/dev/null; }
# run_app NAME IMAGE ROLE APP VERSION PORT NET VOLUMES ENVFILE...: a container on the private network, no ports
run_app() {
  local name=$1 img=$2 role=$3 app=$4 ver=$5 port=$6 net=$7 vols=$8; shift 8
  docker rm -f -v "$name" >/dev/null 2>&1 || true
  local a=() f v
  for f in "$@"; do [ -f "$f" ] && a+=(--env-file "$f"); done
  for v in $vols; do if [ "$role" = production ]; then a+=(-v "$v"); else a+=(-v "${v#*:}"); fi; done
  docker run -d --name "$name" --restart unless-stopped --network "$net" ${a[@]+"${a[@]}"} \
    -e APP_ENV="$role" -e APP_VERSION="$ver" -e PORT="$port" \
    --label paved-road.app="$app" --label paved-road.role="$role" --label paved-road.version="$ver" "$img" </dev/null >/dev/null
}
# site FILE HOST CONTAINER PORT CADDY: Caddy sends HOST to CONTAINER (cloudflared → http://caddy:80 → app)
site() {
  printf 'http://%s {\n\treverse_proxy %s:%s\n}\n' "$2" "$3" "$4" > "$1.tmp" && mv "$1.tmp" "$1"
  reload_caddy "$5"
}
# healthy CONTAINER PORT PATH VERSION CADDY TRIES: from inside the network, until PATH answers with VERSION in it
# (an empty VERSION: any answer)
healthy() {
  local i body
  for i in $(seq 1 "$6"); do
    body=$(docker exec "$5" wget -qO- -T 5 "http://$1:$2$3" 2>/dev/null || true)
    if [ -n "$body" ] && [[ "$body" == *"$4"* ]]; then echo "healthy: $body" >&2; return 0; fi
    echo "attempt $i: ${body:-no answer}" >&2; sleep 5
  done
  docker logs --tail 50 "$1" >&2 || true; return 1
}
SH
REMOTE_LIB+=$'\n'

# ---------- images ----------

# Stream the images over SSH (no registry), or push them to REGISTRY_IMAGE and let the VM pull them by digest with a
# token that never touches its disk.
cmd_push() {
  _tunnel_ssh
  local tag="${PR:+pr-$PR-}$VERSION" imgs=(app:local) img mig="" repo
  docker image inspect app-migrate:local >/dev/null 2>&1 && imgs+=(app-migrate:local)
  repo=$(var REGISTRY_IMAGE)
  if [ -n "$repo" ]; then
    [ -n "${REGISTRY_PASSWORD:-}" ] || die "Set the secret REGISTRY_PASSWORD (a token that may push to $repo), or remove REGISTRY_IMAGE to stream the image over SSH."
    printf '%s' "$REGISTRY_PASSWORD" | docker login "${repo%%/*}" -u "$(need REGISTRY_USER)" --password-stdin >/dev/null
    docker tag app:local "$repo:$APP-$tag"; docker push -q "$repo:$APP-$tag" >/dev/null; img=$(by_digest "$repo:$APP-$tag")
    if [ ${#imgs[@]} = 2 ]; then
      docker tag app-migrate:local "$repo:$APP-migrate-$tag"; docker push -q "$repo:$APP-migrate-$tag" >/dev/null; mig=$(by_digest "$repo:$APP-migrate-$tag")
    fi
    local user; user=$(need REGISTRY_USER)
    for i in "$img" $mig; do
      printf '%s' "$REGISTRY_PASSWORD" | remote_in "$(printf 'docker login %q -u %q --password-stdin >/dev/null && docker pull -q %q >/dev/null; s=$?; docker logout %q >/dev/null; exit $s' "${repo%%/*}" "$user" "$i" "${repo%%/*}")"
    done
  else
    img="$APP:$tag"; docker tag app:local "$img"
    local send=("$img")
    if [ ${#imgs[@]} = 2 ]; then mig="$APP-migrate:$tag"; docker tag app-migrate:local "$mig"; send+=("$mig"); fi
    docker save "${send[@]}" | gzip | remote_in 'gunzip | docker load' >/dev/null
    local here there
    for i in "${send[@]}"; do
      here=$(docker image inspect "$i" --format '{{.Id}}')
      there=$(remote 'docker image inspect "$1" --format "{{.Id}}"' "$i")
      [ "$here" = "$there" ] || die "Image $i on the VM ($there) differs from the one built here ($here)."
    done
  fi
  out image "$img"
  [ -z "$mig" ] || out migrate_image "$mig"
}

_volumes() {
  local v; v=$(var APP_VOLUMES)
  [[ "$v" =~ ^([A-Za-z0-9_.-]+:/[A-Za-z0-9_./-]+( |$))*$ ]] || die "APP_VOLUMES: space-separated name:/path pairs, e.g. $APP-data:/data."
  printf '%s' "$v"
}

# ---------- database ----------

# cmd_migrate: apps.yml `migrate`, once, with the new image against the production database, before stage.
cmd_migrate() {
  local cmd; cmd=$(app_field migrate)
  [ -n "$cmd" ] || { log "no migrate command"; return 0; }
  # blue and green share the database: the previous version must keep working with it
  local here; here=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
  [ -f "$here/workflows/db-guard.yml" ] || [ "$(var DB_GUARD)" = off ] \
    || die "Both colours use one database, so migrations must only add. Keep .github/workflows/db-guard.yml (the Database changes check), or set DB_GUARD=off if you really run without it."
  tremote "$REMOTE_LIB"'
    a=(); for f in "$E/$3.env"; do [ -f "$f" ] && a+=(--env-file "$f"); done
    echo "migrate $3 with $1" >&2
    docker run --rm --network "$4" ${a[@]+"${a[@]}"} -e APP_ENV=production -e APP_VERSION="$5" "$1" sh -c "$2" </dev/null >&2' \
    "${MIGRATE_IMAGE:-${IMAGE:?}}" "$cmd" "$APP" "$NET" "$VERSION"
}

_preview_db() {
  local p; p=$(var PREVIEW_DB)
  if [ -z "$p" ]; then if [ -n "$(app_field migrate)$(app_field seed)" ]; then p=true; else p=false; fi; fi
  [ "$p" = true ]
}

# ---------- Cloudflare: DNS for previews, and the Access check ----------

cf() { # cf METHOD PATH [JSON]: the Cloudflare API with DEPLOY_TOKEN (in the header only)
  if [ $# -ge 3 ]; then
    curl -fsS -X "$1" -H "Authorization: Bearer $DEPLOY_TOKEN" -H 'Content-Type: application/json' --data "$3" "https://api.cloudflare.com/client/v4$2"
  else
    curl -fsS -X "$1" -H "Authorization: Bearer $DEPLOY_TOKEN" "https://api.cloudflare.com/client/v4$2"
  fi
}

# access_covers HOST: is there a self-hosted Access application whose domain or destinations match HOST? Access
# wildcards stand for part of one label (pr-*.example.com), never for a dot.
access_covers() {
  local host=$1 acc page=1 res pats p re
  acc=$(need CLOUDFLARE_ACCOUNT_ID)
  while :; do
    res=$(cf GET "/accounts/$acc/access/apps?page=$page&per_page=100")
    pats=$(jq -r '.result[] | select(.type == "self_hosted") | (.domain // empty), (.destinations[]? | select(.type == "public") | .uri // empty)' <<<"$res")
    while read -r p; do
      [ -n "$p" ] || continue
      p=${p%%/*}; [ "${p#*/}" = "$p" ] || continue   # only apps for the whole host, not a path
      re=$(printf '%s' "$p" | sed -e 's/[.]/\\./g' -e 's/[*]/[^.]*/g')
      [[ "$host" =~ ^${re}$ ]] && { log "Access application covers $host ($p)"; return 0; }
    done <<<"$pats"
    [ "$(jq -r '.result_info.total_pages // 1' <<<"$res")" -gt "$page" ] || break
    page=$((page + 1))
  done
  return 1
}

dns_up() { # dns_up HOST: a proxied CNAME to the tunnel; refuses to take over a record that points elsewhere
  local zone tunnel want cur
  zone=$(need CLOUDFLARE_ZONE_ID); tunnel=$(need TUNNEL_ID); want="$tunnel.cfargotunnel.com"
  cur=$(cf GET "/zones/$zone/dns_records?name=$1" | jq -r '.result[0].content // empty')
  if [ -z "$cur" ]; then
    cf POST "/zones/$zone/dns_records" "$(jq -nc --arg n "$1" --arg c "$want" '{type: "CNAME", name: $n, content: $c, proxied: true, comment: "paved-road preview"}')" >/dev/null
    log "DNS $1 → tunnel"
  elif [ "$cur" != "$want" ]; then die "$1 already exists in DNS and points to $cur, not to the tunnel. Remove it or change PREVIEW_DOMAIN."
  fi
}
dns_down() {
  local zone id; zone=$(need CLOUDFLARE_ZONE_ID)
  for id in $(cf GET "/zones/$zone/dns_records?name=$1" | jq -r --arg c "$(need TUNNEL_ID).cfargotunnel.com" '.result[] | select(.content == $c) | .id'); do
    cf DELETE "/zones/$zone/dns_records/$id" >/dev/null
  done
}

# ---------- previews ----------

_preview_host() { printf 'pr-%s-%s.%s' "${PR:?}" "$APP" "$(need PREVIEW_DOMAIN)"; }

cmd_preview_up() {
  local host vols db=no; host=$(_preview_host); vols=$(_volumes)
  [ -n "${DEPLOY_TOKEN:-}" ] || die "Set the secret DEPLOY_TOKEN (Cloudflare API token: Zone DNS Edit, Access: Apps and Policies Read) for preview addresses."
  if [ "$(var PREVIEW_PUBLIC)" != true ]; then
    access_covers "$host" || die "No Cloudflare Access application covers $host, so the preview would be public. Create one for pr-*.$(need PREVIEW_DOMAIN) (infra/vm-docker-tunnel/README.md), or set PREVIEW_PUBLIC=true for a public demo."
  fi
  _preview_db && db=yes
  tremote "$REMOTE_LIB"'
    name=$1 img=$2 mig=$3 app=$4 pr=$5 ver=$6 port=$7 net=$8 caddy=$9 host=${10} vols=${11} db=${12} migrate=${13} seed=${14}
    envs=("$E/$app.preview.env")
    if [ "$db" = yes ]; then
      sudo /usr/local/sbin/paved-road-db preview-create "$app" "$pr" </dev/null >&2   # writes $E/$app.pr-$pr.env (DATABASE_URL)
      envs+=("$E/$app.pr-$pr.env")
      a=(); for f in "${envs[@]}"; do [ -f "$f" ] && a+=(--env-file "$f"); done
      for c in "$migrate" "$seed"; do
        [ -z "$c" ] || docker run --rm --network "$net" ${a[@]+"${a[@]}"} -e APP_ENV=preview -e APP_VERSION="$ver" "$mig" sh -c "$c" </dev/null >&2
      done
    fi
    run_app "$name" "$img" preview "$app" "$ver" "$port" "$net" "$vols" "${envs[@]}"
    site "$E/caddy/sites/$name.caddy" "$host" "$name" "$port" "$caddy"' \
    "$PREVIEW_NAME" "${IMAGE:?}" "${MIGRATE_IMAGE:-$IMAGE}" "$APP" "$PR" "$VERSION" "$PORT" "$NET" "$CADDY" "$host" "$vols" "$db" \
    "$(app_field migrate)" "$(app_field seed)"
  dns_up "$host"
  out url "https://$host"
}

# The preview is behind Access, so check it from inside the network: no way past the sign-in is needed.
cmd_check_preview() {
  tremote "$REMOTE_LIB"'healthy "$1" "$2" "$3" "$4" "$5" 24' "$PREVIEW_NAME" "$PORT" "$HEALTH_PATH" "$VERSION" "$CADDY"
}

cmd_preview_down() {
  local host; host=$(_preview_host)
  tremote "$REMOTE_LIB"'
    docker rm -f -v "$1" >/dev/null 2>&1 || true
    rm -f "$E/caddy/sites/$1.caddy"; reload_caddy "$4"
    sudo /usr/local/sbin/paved-road-db preview-drop "$2" "$3" </dev/null >&2 || true
    docker images --format "{{.Repository}}:{{.Tag}}" | grep -E "^$2(-migrate)?:pr-$3-" | xargs -r docker rmi >/dev/null 2>&1 || true' \
    "$PREVIEW_NAME" "$APP" "$PR" "$CADDY"
  if [ -n "${DEPLOY_TOKEN:-}" ]; then dns_down "$host"; else log "no DEPLOY_TOKEN: remove the DNS record $host yourself"; fi
}

# ---------- release: blue/green ----------

_live() { tremote 'cat "/var/lib/paved-road/$1.live" 2>/dev/null || true' "$APP"; }

cmd_stage() {
  local live cand vols; live=$(_live); vols=$(_volumes)
  if [ "$live" = "$APP-blue" ]; then cand="$APP-green"; else cand="$APP-blue"; fi
  tremote "$REMOTE_LIB"'run_app "$1" "$2" production "$3" "$4" "$5" "$6" "$7" "$E/$3.env"' \
    "$cand" "${IMAGE:?}" "$APP" "$VERSION" "$PORT" "$NET" "$vols"
  out live "$live"; out candidate "$cand"; out candidate_url ""
  log "candidate $cand ($VERSION) runs without traffic; live: ${live:-none}"
}

cmd_check_candidate() {
  tremote "$REMOTE_LIB"'healthy "$1" "$2" "$3" "$4" "$5" 12' "${CANDIDATE:?}" "$PORT" "$HEALTH_PATH" "$VERSION" "$CADDY"
}

# _point CONTAINER: production traffic to CONTAINER (a Caddy reload), and remember live/previous
_point() {
  local host; host=$(need PRODUCTION_HOST)
  tremote "$REMOTE_LIB"'
    [ "$(docker inspect -f "{{.State.Running}}" "$1" 2>/dev/null)" = true ] || { echo "container $1 is not running" >&2; exit 1; }
    site "$E/caddy/sites/$2.caddy" "$3" "$1" "$4" "$5"
    cur=$(cat "$P/$2.live" 2>/dev/null || true)
    [ "$cur" = "$1" ] || { [ -z "$cur" ] || echo "$cur" > "$P/$2.previous"; echo "$1" > "$P/$2.live"; }' \
    "$1" "$APP" "$host" "$PORT" "$CADDY"
}

cmd_promote() { _point "${CANDIDATE:?}"; }

cmd_discard() {
  tremote '
    [ "$(cat "/var/lib/paved-road/$2.live" 2>/dev/null)" = "$1" ] && { echo "$1 is live; not removed" >&2; exit 0; }
    docker rm -f "$1" >/dev/null 2>&1 || true
    [ "$(cat "/var/lib/paved-road/$2.previous" 2>/dev/null)" != "$1" ] || rm -f "/var/lib/paved-road/$2.previous"' \
    "${CANDIDATE:?}" "$APP"
}

# TARGET: empty = the previous colour; else the container (shop-blue) or just the colour (blue)
cmd_rollback() {
  local live target=${TARGET:-}
  live=$(_live)
  case "$target" in blue|green) target="$APP-$target" ;; esac
  [ -n "$target" ] || target=$(tremote 'cat "/var/lib/paved-road/$1.previous" 2>/dev/null || true' "$APP")
  [ -n "$target" ] || die "No previous version recorded on the VM."
  [[ "$target" =~ ^$APP-(blue|green)$ ]] || die "Rollback target must be $APP-blue or $APP-green (or blue/green), not $target."
  tremote 'docker start "$1" >/dev/null' "$target"
  tremote "$REMOTE_LIB"'healthy "$1" "$2" "$3" "" "$4" 6' "$target" "$PORT" "$HEALTH_PATH" "$CADDY"
  _point "$target"
  # the version rolled away from stops (kept for a roll forward), like the previous one after a release
  [ -z "$live" ] || [ "$live" = "$target" ] || tremote 'docker stop "$1" >/dev/null' "$live"
  out from "$live"; out to "$target"
}

# Blue and green both stay (live and previous); remove anything older of this app, and unused images. The previous
# colour is stopped, not removed: a running old version would still do its background work (scheduled jobs, syncs)
# against the production database with the old code. Rollback starts it again (docker start).
cmd_cleanup() {
  tremote '
    live=$(cat "/var/lib/paved-road/$1.live" 2>/dev/null || true)
    for c in $(docker ps -a --filter "label=paved-road.app=$1" --filter label=paved-road.role=production --format "{{.Names}}"); do
      if [ "$c" = "$1-blue" ] || [ "$c" = "$1-green" ]; then
        [ -z "$live" ] || [ "$c" = "$live" ] || { docker stop "$c" >/dev/null && echo "stopped the previous version $c (kept for rollback)" >&2; }
      else docker rm -f "$c" >/dev/null; fi
    done
    docker image prune -af --filter "until=168h" >/dev/null || true' "$APP"
}

cmd_live_url() { local h; h=$(need PRODUCTION_HOST); out url "https://$h"; }

# PRODUCTION_CHECK=vm: the release checks production on the VM, through Caddy with the production host name, instead
# of over the internet. For a zone where Cloudflare challenges GitHub's runners (Bot Fight Mode cannot be skipped on
# the free plan). Proves the switch (host → live container → VERSION); the tunnel and Access are not in the path.
cmd_check_live() {
  local host; host=$(need PRODUCTION_HOST)
  tremote '
    for i in 1 2 3 4 5 6; do
      body=$(docker exec "$1" wget -qO- -T 5 --header "Host: $2" "http://127.0.0.1:80$3" 2>/dev/null || true)
      if [ -n "$body" ] && [[ "$body" == *"$4"* ]]; then echo "healthy via Caddy ($2): $body"; exit 0; fi
      echo "attempt $i: ${body:-no answer}" >&2; sleep 10
    done
    exit 1' "$CADDY" "$host" "${HEALTH_PATH:?}" "${VERSION:?}"
}

# ---------- quarterly restore drill (restore-drill.yml) ----------

# The VM restores the latest off-site snapshot into a scratch database and reports row counts. The restic password
# stays on the VM; GitHub only starts the root-owned script.
cmd_restore_drill() {
  local dbs; dbs=$(need RESTORE_DRILL_DATABASES)
  [[ "$dbs" =~ ^[a-z0-9_]+(,[a-z0-9_]+)*$ ]] || die "RESTORE_DRILL_DATABASES: database names separated by commas."
  tremote 'for d in ${1//,/ }; do sudo /usr/local/sbin/paved-road-restore-drill "$d" </dev/null; done' "$dbs"
}
