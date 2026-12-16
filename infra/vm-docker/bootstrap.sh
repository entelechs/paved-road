#!/usr/bin/env bash
# One-time set-up of a VM for DEPLOY_TARGET=vm-docker (Ubuntu/Debian; any cloud or on-premises). Run as root ON the VM:
#
#   APP_NAME=shop DEPLOY_PUBKEY="ssh-ed25519 AAAA… github-deploy" ./bootstrap.sh
#
# Installs Docker and Caddy (automatic HTTPS), creates the user `deploy` that GitHub logs in as (Docker, the Caddy site
# folder and `systemctl reload caddy`, nothing else), and the folders the adapter uses.
# Afterwards, by hand:
#   - DNS: PRODUCTION_HOST and *.PREVIEW_DOMAIN point at this VM; ports 80 and 443 open, 22 only from where you deploy.
#   - Preview sign-in: define the Caddy snippet `preview_auth` in /etc/caddy/Caddyfile (example below, oauth2-proxy
#     against Entra ID or Google). Without it previews do not load; set PREVIEW_PUBLIC=true only for public demos.
#   - App settings and secrets: /etc/paved-road/<app>.env (production) and <app>.preview.env (test data), mode 600.
# One VM for previews and production is fine for small apps; give production its own VM when it matters.
set -euo pipefail
: "${APP_NAME:?}" "${DEPLOY_PUBKEY:?}"

apt-get update -q
apt-get install -yq ca-certificates curl gnupg debian-keyring debian-archive-keyring apt-transport-https unattended-upgrades
command -v docker >/dev/null || curl -fsSL https://get.docker.com | sh
if ! command -v caddy >/dev/null; then
  curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/gpg.key | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -1sLf https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt > /etc/apt/sources.list.d/caddy-stable.list
  apt-get update -q && apt-get install -yq caddy
fi

id deploy >/dev/null 2>&1 || useradd -m -s /bin/bash deploy
usermod -aG docker deploy
install -d -m 700 -o deploy -g deploy ~deploy/.ssh
grep -qxF "$DEPLOY_PUBKEY" ~deploy/.ssh/authorized_keys 2>/dev/null || echo "$DEPLOY_PUBKEY" >> ~deploy/.ssh/authorized_keys
chown deploy:deploy ~deploy/.ssh/authorized_keys && chmod 600 ~deploy/.ssh/authorized_keys
echo 'deploy ALL=(root) NOPASSWD: /usr/bin/systemctl reload caddy' > /etc/sudoers.d/paved-road && chmod 440 /etc/sudoers.d/paved-road

install -d -m 755 -o deploy -g deploy /etc/caddy/sites /var/lib/paved-road
install -d -m 750 -o root -g deploy /etc/paved-road
grep -q 'import sites/\*' /etc/caddy/Caddyfile 2>/dev/null || cat > /etc/caddy/Caddyfile <<'CADDY'
{
	# email ops@example.com   # for Let's Encrypt notices
}

# Sign-in for previews. Example with oauth2-proxy (run it as a container on 127.0.0.1:4180, configured for Entra ID
# or Google with the allowed group), then uncomment:
(preview_auth) {
	# forward_auth 127.0.0.1:4180 {
	# 	uri /oauth2/auth
	# 	copy_headers X-Auth-Request-User X-Auth-Request-Email
	# }
	respond "Preview sign-in is not configured on this server." 403
}

import sites/*
CADDY
systemctl enable --now caddy && systemctl reload caddy
touch "/etc/paved-road/$APP_NAME.env" "/etc/paved-road/$APP_NAME.preview.env"
chown root:deploy /etc/paved-road/*.env && chmod 640 /etc/paved-road/*.env

echo
echo "Done. GitHub (environment per VM): DEPLOY_TARGET=vm-docker, APP_NAME=$APP_NAME, SSH_HOST=<this host>, SSH_USER=deploy,"
echo "SSH_KNOWN_HOSTS=\"$(ssh-keyscan -t ed25519 localhost 2>/dev/null | sed "s/^localhost/<host>/")\","
echo "PRODUCTION_HOST / PREVIEW_DOMAIN, and the secret SSH_PRIVATE_KEY (the private half of DEPLOY_PUBKEY)."
