#!/usr/bin/env bash
# One-time set-up of a VM for DEPLOY_TARGET=vm-docker-tunnel (Ubuntu/Debian). Copy this folder to the VM and run it
# as root, from the folder. Safe to run again. The checklist around it is README.md in this folder.
#
#   DEPLOY_PUBKEY="ssh-ed25519 AAAA… github-deploy" ADMIN_PUBKEY="ssh-ed25519 AAAA… you" \
#   TUNNEL_TOKEN="eyJh…" APPS="shop fleet" POSTGRES=yes ./bootstrap.sh
#
# Settings (environment):
#   DEPLOY_PUBKEY      the public half of the GitHub secret SSH_PRIVATE_KEY; user deploy (Docker, the Caddy sites)
#   ADMIN_PUBKEY       optional: user admin with sudo, for people
#   TUNNEL_TOKEN       the tunnel's token (Cloudflare dashboard); a pasted "cloudflared ... --token eyJ…" works too
#   APPS               app names (apps.yml names, or APP_NAME): env files, and with POSTGRES=yes a database each
#   POSTGRES=yes       one shared Postgres (default yes); previews get their own databases through paved-road-db
#   RESTIC_REPOSITORY  optional off-site backups, e.g. sftp:u123456@u123456.your-storagebox.de:paved-road
#                      (Hetzner Storage Box: a RELATIVE path after the colon; restic runs in a container)
#   RESTIC_PASSWORD    optional; a new one is made and printed once when empty: keep it in your password vault
#   CLOSE_PUBLIC_SSH=yes  after you have logged in through the tunnel once: the firewall then drops public SSH too
#
# What it does: Docker, unattended security updates, key-only SSH, a firewall that lets nothing in (except SSH from
# the tunnel's own Docker network, and public SSH until CLOSE_PUBLIC_SSH=yes), Caddy + cloudflared (+ Postgres) in
# /opt/paved-road, the root-owned helpers in /usr/local/sbin, and the nightly backup timer.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
: "${DEPLOY_PUBKEY:?set DEPLOY_PUBKEY (the public key of the GitHub secret SSH_PRIVATE_KEY)}"
POSTGRES=${POSTGRES:-yes}
E=/etc/paved-road
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
die() { echo "bootstrap: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run as root"

# The tunnel token: pasted tokens often still carry "cloudflared tunnel run --token " or quotes.
t=${TUNNEL_TOKEN:-}
if [ -z "$t" ] && [ -f "$E/tunnel.env" ]; then t=$(sed -n 's/^TUNNEL_TOKEN=//p' "$E/tunnel.env"); fi
t=$(printf '%s' "$t" | tr -d '"'"'"'\r\n' | sed -E 's/^.*--token[ =]+//; s/^[[:space:]]+//; s/[[:space:]].*$//')
[ -n "$t" ] || die "set TUNNEL_TOKEN (Zero Trust → Networks → Tunnels → your tunnel → install: the part after --token)"
p=$t; while [ $(( ${#p} % 4 )) -ne 0 ]; do p="$p="; done
json=$(printf '%s' "$p" | base64 -d 2>/dev/null || true)
grep -q '"t"' <<<"$json" && grep -q '"a"' <<<"$json" || die "TUNNEL_TOKEN does not look like a tunnel token (base64 JSON with a, t, s). Copy it again from the dashboard."

say "1. Packages, Docker and automatic security updates"
apt-get update -q
apt-get install -yq ca-certificates curl jq openssl ufw unattended-upgrades
command -v docker >/dev/null || curl -fsSL https://get.docker.com | sh
printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' > /etc/apt/apt.conf.d/20auto-upgrades
systemctl enable --now unattended-upgrades docker >/dev/null

say "2. Users: deploy (GitHub) and admin (people); SSH with keys only"
adduser_key() { # adduser_key USER KEY [GROUPS]
  id "$1" >/dev/null 2>&1 || useradd -m -s /bin/bash "$1"
  [ -z "${3:-}" ] || usermod -aG "$3" "$1"
  install -d -m 700 -o "$1" -g "$1" "/home/$1/.ssh"
  grep -qxF "$2" "/home/$1/.ssh/authorized_keys" 2>/dev/null || echo "$2" >> "/home/$1/.ssh/authorized_keys"
  chown "$1:$1" "/home/$1/.ssh/authorized_keys"; chmod 600 "/home/$1/.ssh/authorized_keys"
}
adduser_key deploy "$DEPLOY_PUBKEY" docker   # note: Docker access is root-equivalent; deploy only comes in through Access
if [ -n "${ADMIN_PUBKEY:-}" ]; then
  adduser_key admin "$ADMIN_PUBKEY" sudo
  echo 'admin ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/90-admin && chmod 440 /etc/sudoers.d/90-admin
  root_login=no
else
  root_login=prohibit-password   # no admin user: keep root's key login, or you lock yourself out
fi
cat > /etc/ssh/sshd_config.d/10-paved-road.conf <<SSHD
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin $root_login
X11Forwarding no
SSHD
sshd -t   # stops here if the config is wrong
systemctl reload ssh 2>/dev/null || systemctl reload sshd

say "3. Folders, Caddy and cloudflared (and Postgres) in /opt/paved-road"
install -d -m 750 -o root -g deploy "$E"
install -d -m 755 -o root -g deploy "$E/caddy"
install -d -m 755 -o deploy -g deploy "$E/caddy/sites" /var/lib/paved-road
install -d -m 700 /var/backups/paved-road /opt/paved-road
install -m 644 "$HERE/compose.yml" /opt/paved-road/compose.yml
[ -f "$E/caddy/Caddyfile" ] || install -m 644 "$HERE/Caddyfile" "$E/caddy/Caddyfile"
for s in paved-road-db paved-road-backup paved-road-restore-drill; do install -m 755 "$HERE/$s.sh" "/usr/local/sbin/$s"; done
install -m 644 "$HERE/paved-road-restic.sh" /usr/local/sbin/paved-road-restic
[ -f "$E/paved-road.conf" ] || printf 'PG_CONTAINER=paved-road-postgres\nPG_HOST=paved-road-postgres\nBACKUP_DIR=/var/backups/paved-road\n' > "$E/paved-road.conf"
umask 077
printf 'TUNNEL_TOKEN=%s\n' "$t" > "$E/tunnel.env"
[ -f "$E/postgres.env" ] || printf 'POSTGRES_PASSWORD=%s\n' "$(openssl rand -hex 24)" > "$E/postgres.env"
umask 022
chmod 600 "$E/tunnel.env" "$E/postgres.env"
profile=(); [ "$POSTGRES" = yes ] && profile=(--profile postgres)
docker compose -f /opt/paved-road/compose.yml "${profile[@]}" up -d
if [ "$POSTGRES" = yes ]; then
  for _ in $(seq 1 30); do docker exec paved-road-postgres pg_isready -U postgres >/dev/null 2>&1 && break; sleep 2; done
fi

say "4. App settings and databases"
for app in ${APPS:-}; do
  [[ "$app" =~ ^[a-z][a-z0-9-]{0,29}$ ]] || die "app name '$app': lowercase letters, digits and dashes"
  for f in "$E/$app.env" "$E/$app.preview.env"; do touch "$f"; chown root:deploy "$f"; chmod 640 "$f"; done
  [ "$POSTGRES" != yes ] || /usr/local/sbin/paved-road-db app-create "$app"
done
# deploy may make and drop preview databases and start the restore drill, nothing else as root
cat > /etc/sudoers.d/paved-road <<'SUDO'
deploy ALL=(root) NOPASSWD: /usr/local/sbin/paved-road-db preview-create *, /usr/local/sbin/paved-road-db preview-drop *, /usr/local/sbin/paved-road-restore-drill *
SUDO
chmod 440 /etc/sudoers.d/paved-road && visudo -cq

say "5. Nightly backup at 02:30 (and off-site with restic, if set)"
if [ -n "${RESTIC_REPOSITORY:-}" ]; then
  case "$RESTIC_REPOSITORY" in
    sftp:*your-storagebox.de:/*) die "RESTIC_REPOSITORY: use a relative path on a Storage Box (…your-storagebox.de:paved-road), not an absolute one." ;;
  esac
  install -d -m 700 "$E/restic-ssh"
  [ -f "$E/restic-ssh/id_ed25519" ] || ssh-keygen -q -t ed25519 -N '' -C "paved-road-backup@$(hostname)" -f "$E/restic-ssh/id_ed25519"
  hostpart=${RESTIC_REPOSITORY#sftp:}; hostpart=${hostpart%%:*}; host=${hostpart#*@}
  port=22; case "$host" in *your-storagebox.de) port=23 ;; esac
  cat > "$E/restic-ssh/config" <<CFG
Host $host
  Port $port
  IdentityFile /root/.ssh/id_ed25519
  UserKnownHostsFile /root/.ssh/known_hosts
  UpdateHostKeys no
  ServerAliveInterval 60
CFG
  ssh-keyscan -p "$port" "$host" > "$E/restic-ssh/known_hosts" 2>/dev/null || true
  chown -R root:root "$E/restic-ssh"; chmod 600 "$E/restic-ssh/"*
  new_pw=""
  if [ ! -f "$E/restic.env" ]; then
    pw=${RESTIC_PASSWORD:-}; [ -n "$pw" ] || { pw=$(openssl rand -base64 32); new_pw=$pw; }
    (umask 077; printf 'RESTIC_REPOSITORY=%s\nRESTIC_PASSWORD=%s\n' "$RESTIC_REPOSITORY" "$pw" > "$E/restic.env")
  fi
fi
if [ "$POSTGRES" = yes ]; then
  cat > /etc/systemd/system/paved-road-backup.service <<'UNIT'
[Unit]
Description=paved road: database backup (and off-site with restic)
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/paved-road-backup
UNIT
  cat > /etc/systemd/system/paved-road-backup.timer <<'UNIT'
[Unit]
Description=paved road: nightly database backup
[Timer]
OnCalendar=*-*-* 02:30:00
Persistent=true
[Install]
WantedBy=timers.target
UNIT
  systemctl daemon-reload && systemctl enable --now paved-road-backup.timer >/dev/null
fi

say "6. Firewall: nothing comes in, except SSH from the tunnel's network"
ufw --force default deny incoming >/dev/null
ufw --force default allow outgoing >/dev/null
ufw allow in on pr0 to any port 22 proto tcp >/dev/null   # cloudflared → sshd (host.docker.internal:22)
if [ "${CLOSE_PUBLIC_SSH:-no}" = yes ]; then ufw delete allow 22/tcp >/dev/null 2>&1 || true; public="closed"
else ufw allow 22/tcp >/dev/null; public="still OPEN: log in once through the tunnel, then run again with CLOSE_PUBLIC_SSH=yes"; fi
ufw --force enable >/dev/null

echo
echo "Done. Public SSH: $public."
[ -z "${new_pw:-}" ] || echo "restic password (shown once, store it in your password vault; without it backups cannot be read): $new_pw"
[ -z "${RESTIC_REPOSITORY:-}" ] || echo "Storage Box key: cat $E/restic-ssh/id_ed25519.pub | ssh -p23 <user>@<user>.your-storagebox.de install-ssh-key"
echo "App settings and secrets: $E/<app>.env (production) and <app>.preview.env (test data only)."
echo "GitHub (per environment): DEPLOY_TARGET=vm-docker-tunnel, SSH_HOST=<the SSH hostname behind Access>,"
echo "SSH_KNOWN_HOSTS=\"<SSH_HOST> $(cut -d' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub)\", PRODUCTION_HOST, PREVIEW_DOMAIN,"
echo "CLOUDFLARE_ZONE_ID, CLOUDFLARE_ACCOUNT_ID, TUNNEL_ID; secrets SSH_PRIVATE_KEY, CF_ACCESS_CLIENT_ID, CF_ACCESS_CLIENT_SECRET, DEPLOY_TOKEN."
