# Adapter: any Linux VM with Docker and Caddy, over SSH (Hetzner, DigitalOcean, an Azure/AWS VM, or on-premises).
# Set-up: infra/vm-docker/bootstrap.sh on the VM. No registry needed: the image is streamed over SSH.
#
# Variables (per GitHub environment): SSH_HOST, SSH_USER (default deploy), SSH_KNOWN_HOSTS (the host's key line),
#   PRODUCTION_HOST (e.g. app.example.com), PREVIEW_DOMAIN (previews on pr-<n>-<app>.<domain>)
# Secrets: SSH_PRIVATE_KEY
# App settings and secrets live on the VM, not in GitHub: /etc/paved-road/<app>.env and <app>.preview.env.
#
# Blue/green: every release is its own container on a free localhost port; Caddy points the host name at the live
# one. The previous container keeps running, so rollback is a Caddy reload.

_ssh_setup() {
  [ -n "${_SSH_READY:-}" ] && return
  [ -n "${SSH_PRIVATE_KEY:-}" ] || die "Set the secret SSH_PRIVATE_KEY."
  local kh; kh=$(need SSH_KNOWN_HOSTS)
  mkdir -p ~/.ssh && chmod 700 ~/.ssh
  printf '%s\n' "$SSH_PRIVATE_KEY" > ~/.ssh/deploy_key && chmod 600 ~/.ssh/deploy_key
  printf '%s\n' "$kh" > ~/.ssh/known_hosts_deploy
  SSH_TARGET="$(var SSH_USER deploy)@$(need SSH_HOST)"
  SSH_OPTS=(-i ~/.ssh/deploy_key -o UserKnownHostsFile=~/.ssh/known_hosts_deploy -o StrictHostKeyChecking=yes -o BatchMode=yes)
  _SSH_READY=1
}
# remote 'script' args...: run a bash script on the VM with positional arguments (no string gluing)
# (ssh joins its arguments into one remote command line, so each argument is quoted with %q first)
remote() {
  _ssh_setup; local script=$1; shift
  ssh "${SSH_OPTS[@]}" "$SSH_TARGET" "bash -s -- $(printf '%q ' "$@")" <<<"set -euo pipefail; $script"
}

# Shared remote functions: run a container on a free localhost port, print the port.
read -r -d '' REMOTE_LIB <<'SH' || true
run_app() { # run_app NAME IMAGE ENVFILE ROLE APP VERSION PORT
  docker rm -f "$1" >/dev/null 2>&1 || true
  local ef=(); [ -f "$3" ] && ef=(--env-file "$3")
  docker run -d --name "$1" --restart unless-stopped ${ef[@]+"${ef[@]}"} \
    -e APP_ENV="$4" -e APP_VERSION="$6" -e PORT="$7" \
    --label paved-road.app="$5" --label paved-road.role="$4" --label paved-road.version="$6" \
    -p "127.0.0.1::$7" "$2" >/dev/null
  docker port "$1" "$7/tcp" | head -1 | sed 's/.*://'
}
site() { # site FILE HOST PORT PROTECTED: a Caddy site; /health stays open, the rest behind the preview sign-in
  if [ "$4" = yes ]; then
    printf '%s {\n\thandle /health {\n\t\treverse_proxy 127.0.0.1:%s\n\t}\n\thandle {\n\t\timport preview_auth\n\t\treverse_proxy 127.0.0.1:%s\n\t}\n}\n' "$2" "$3" "$3" > "$1"
  else
    printf '%s {\n\treverse_proxy 127.0.0.1:%s\n}\n' "$2" "$3" > "$1"
  fi
  sudo systemctl reload caddy
}
SH

cmd_push() {
  _ssh_setup
  local img="$APP:${PR:+pr-$PR-}$VERSION"
  docker tag app:local "$img"
  docker save "$img" | gzip | ssh "${SSH_OPTS[@]}" "$SSH_TARGET" 'gunzip | docker load' >/dev/null
  # no registry digest here: check that the VM has exactly the image that was built and scanned
  local here there
  here=$(docker image inspect "$img" --format '{{.Id}}')
  there=$(remote 'docker image inspect "$1" --format "{{.Id}}"' "$img")
  [ "$here" = "$there" ] || die "Image on the VM ($there) differs from the one built here ($here)."
  out image "$img"
}

cmd_preview_up() {
  local domain host protected=yes
  domain=$(need PREVIEW_DOMAIN); host="pr-$PR-$APP.$domain"
  [ "$(var PREVIEW_PUBLIC)" = true ] && protected=no
  remote "$REMOTE_LIB"'
    port=$(run_app "$1" "$2" "/etc/paved-road/$3.preview.env" preview "$3" "$4" "$5")
    site "/etc/caddy/sites/$1.caddy" "$6" "$port" "$7"' \
    "$PREVIEW_NAME" "$IMAGE" "$APP" "$VERSION" "$PORT" "$host" "$protected"
  out url "https://$host"
}

cmd_preview_down() {
  remote '
    docker rm -f "$1" >/dev/null 2>&1 || true
    rm -f "/etc/caddy/sites/$1.caddy"; sudo systemctl reload caddy
    docker images --format "{{.Repository}}:{{.Tag}}" "$2" | grep ":pr-$3-" | xargs -r docker rmi >/dev/null || true' \
    "$PREVIEW_NAME" "$APP" "$PR"
}

cmd_stage() {
  local live port
  live=$(remote 'cat "/var/lib/paved-road/$1.live" 2>/dev/null || true' "$APP")
  port=$(remote "$REMOTE_LIB"'
    run_app "$1-$3" "$2" "/etc/paved-road/$1.env" production "$1" "$3" "$4"' "$APP" "$IMAGE" "$VERSION" "$PORT")
  out live "$live"; out candidate "$APP-$VERSION"; out candidate_url ""
  log "candidate $APP-$VERSION on localhost:$port (checked over SSH)"
}

# The candidate only listens on the VM's localhost, so check it from there.
cmd_check_candidate() {
  remote '
    port=$(docker port "$1" "$3/tcp" | head -1 | sed "s/.*://")
    for i in $(seq 1 12); do
      body=$(curl -s --max-time 5 "http://127.0.0.1:$port/health" || true)
      case "$body" in *"$2"*) echo "healthy: $body" >&2; exit 0;; esac
      echo "attempt $i: ${body:-no answer}" >&2; sleep 5
    done
    docker logs --tail 50 "$1" >&2; exit 1' "${CANDIDATE:?}" "$VERSION" "$PORT"
}

# _point CONTAINER: send production traffic to CONTAINER and remember live/previous
_point() {
  local host; host=$(need PRODUCTION_HOST)
  remote "$REMOTE_LIB"'
    port=$(docker port "$1" "$4/tcp" | head -1 | sed "s/.*://")
    [ -n "$port" ] || { echo "container $1 is not running" >&2; exit 1; }
    site "/etc/caddy/sites/$2.caddy" "$3" "$port" no
    cur=$(cat "/var/lib/paved-road/$2.live" 2>/dev/null || true)
    [ "$cur" = "$1" ] || { [ -z "$cur" ] || echo "$cur" > "/var/lib/paved-road/$2.previous"; echo "$1" > "/var/lib/paved-road/$2.live"; }' \
    "$1" "$APP" "$host" "$PORT"
}

cmd_promote() { _point "${CANDIDATE:?}"; }

# (after an automatic rollback the failed version is recorded as "previous"; forget it, its container is gone)
cmd_discard() {
  remote '
    docker rm -f "$1" >/dev/null 2>&1 || true
    [ "$(cat "/var/lib/paved-road/$2.previous" 2>/dev/null)" != "$1" ] || rm -f "/var/lib/paved-road/$2.previous"' \
    "${CANDIDATE:?}" "$APP"
}

cmd_rollback() {
  local live target=${TARGET:-}
  live=$(remote 'cat "/var/lib/paved-road/$1.live" 2>/dev/null || true' "$APP")
  [ -n "$target" ] || target=$(remote 'cat "/var/lib/paved-road/$1.previous" 2>/dev/null || true' "$APP")
  [ -n "$target" ] || die "No previous version recorded on the VM."
  remote 'docker start "$1" >/dev/null' "$target"
  _point "$target"
  out from "$live"; out to "$target"
}

# Keep the live and the previous release containers; remove older ones and their images.
cmd_cleanup() {
  remote '
    keep1=$(cat "/var/lib/paved-road/$1.live" 2>/dev/null || true); keep2=$(cat "/var/lib/paved-road/$1.previous" 2>/dev/null || true)
    for c in $(docker ps -a --filter "label=paved-road.app=$1" --filter label=paved-road.role=production --format "{{.Names}}"); do
      [ "$c" = "$keep1" ] || [ "$c" = "$keep2" ] || docker rm -f "$c" >/dev/null
    done
    docker image prune -af --filter "until=168h" >/dev/null || true' "$APP"
}

cmd_live_url() { local h; h=$(need PRODUCTION_HOST); out url "https://$h"; }
