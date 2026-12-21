# vm-docker-tunnel: a VM with no open ports

`DEPLOY_TARGET=vm-docker-tunnel` runs the apps on one Linux VM (Hetzner, or any other) that accepts **no connection
from the internet**. Everything comes in through a Cloudflare Tunnel that the VM opens itself:

```mermaid
flowchart LR
  U[People] -->|https, company sign-in| A[Cloudflare Access]
  GH[GitHub Actions] -->|SSH, service token| A
  A --> T[Tunnel]
  subgraph VM [VM: firewall drops everything incoming]
    T --> CF[cloudflared]
    CF -->|ssh hostname| SSH[sshd]
    CF -->|every other hostname| C[Caddy]
    C --> B[shop-blue]
    C -.-> G[shop-green]
    C --> P[shop-pr-12]
    B & G & P --> DB[(Postgres:<br/>shop, shop_pr_12)]
  end
  DB -->|nightly, encrypted| R[(restic: Storage Box)]
```

- **Releases** are blue/green: the new version starts in the idle colour without traffic and is checked from inside
  the Docker network. The switch rewrites the app's Caddy site and reloads Caddy (no dropped requests). The old
  colour keeps running, so Rollback is a Caddy reload: seconds.
- **Migrations** (`migrate` in `apps.yml`) run once with the new image before it starts. Both colours use the same
  database, so a migration may only add: the *Database changes* check (`db-guard.yml`) is required, and the adapter
  refuses to migrate without it.
- **Previews** are `pr-<n>-<app>.<PREVIEW_DOMAIN>`: one level under the domain, so the free certificate covers them.
  Each gets its own database (`<app>_pr_<n>`), migrated and seeded, dropped when the pull request closes. The adapter
  only creates the preview's DNS record after it has seen an Access application that covers the name.
- **GitHub never holds** the Postgres superuser password or the restic password. Preview databases and the restore
  drill go through root-owned scripts that the user `deploy` may start with `sudo`, and nothing else.

About 45 minutes the first time. You need a Cloudflare account with the domain, a VM with Ubuntu 24.04, and the
GitHub repository made from the template.

## 1. The tunnel (Cloudflare Zero Trust)

1. Networks → Tunnels → **Create a tunnel** (cloudflared), name it after the server. Copy the token (the long part
   after `--token`; pasting the whole command also works, bootstrap strips it).
2. Note the tunnel's ID (`TUNNEL_ID`). Public hostnames:
   - `ssh.<domain>` → `ssh://host.docker.internal:22`
   - each production host, e.g. `shop.<domain>` → `http://caddy:80`
   - **catch-all rule** (the last one) → `http://caddy:80` instead of 404. Previews then only need a DNS record,
     which the pipeline adds and removes; the tunnel's configuration is never edited by CI. Caddy answers 404 to any
     name it does not know.

## 2. Access applications (Zero Trust → Access → Applications)

| Application (self-hosted) | Domain | Policy |
|---|---|---|
| SSH for deploys | `ssh.<domain>` | **Service Auth** with a new service token `github-deploy` only (no people) |
| Each app | `shop.<domain>` | Allow: your company sign-in, the group that uses it |
| Health check of each app | `shop.<domain>/health` (or the app's `health` path) | **Service Auth** with a second service token `github-health` only. The release and the monitor check the version from GitHub with it; that token reaches nothing else. (A **Bypass** for Everyone also works, but makes the version public.) |
| Previews | `pr-*.<domain>` | Allow: the people who test (e.g. the IT group). One wildcard covers every app and pull request |

Access wildcards stand for part of one label: `pr-*.<domain>` covers `pr-12-shop.<domain>`, not `a.b.<domain>`.
Save the service token's Client ID and Secret: they become the GitHub secrets `CF_ACCESS_CLIENT_ID` and
`CF_ACCESS_CLIENT_SECRET` (in the environments `preview` and `production`). Those of `github-health` become the
repository secrets `HEALTH_ACCESS_CLIENT_ID` and `HEALTH_ACCESS_CLIENT_SECRET`: repository level, because the
monitor runs without an environment. The app can check the Access token itself as well (header `Cf-Access-Jwt-Assertion`).

## 3. The VM

1. Create it with your SSH key. With Hetzner, also add a Cloud Firewall that allows no inbound traffic once step 4
   works.
2. Make a deploy key pair on your laptop: `ssh-keygen -t ed25519 -N '' -f deploy -C github-deploy`.
3. Copy this folder to the VM and run, as root:

   ```bash
   DEPLOY_PUBKEY="$(cat deploy.pub)" ADMIN_PUBKEY="ssh-ed25519 AAAA… you" TUNNEL_TOKEN="eyJh…" \
   APPS="shop fleet" POSTGRES=yes RESTIC_REPOSITORY="sftp:u123456@u123456.your-storagebox.de:paved-road" \
   ./bootstrap.sh
   ```

   It prints the restic password once (keep it in your password vault), the Storage Box key command, and the host
   key line for `SSH_KNOWN_HOSTS`.
4. From your laptop, through the tunnel (needs `cloudflared` locally and your own Access login for `ssh.<domain>`
   as well, or the service token):
   `ssh -o ProxyCommand='cloudflared access ssh --hostname %h' admin@ssh.<domain>`. When that works, run bootstrap
   again with `CLOSE_PUBLIC_SSH=yes`.
5. App settings and secrets: `/etc/paved-road/<app>.env` (production) and `<app>.preview.env` (test data only).
   bootstrap already put `DATABASE_URL` in `<app>.env`; previews get theirs per pull request.

## 4. GitHub

Variables in both environments `preview` and `production` (with `apps.yml`, per app as `<APP>_<NAME>`, e.g.
`SHOP_PRODUCTION_HOST`):

| Variable | Example |
|---|---|
| `DEPLOY_TARGET` | `vm-docker-tunnel` (repository variable) |
| `SSH_HOST` | `ssh.example.com` |
| `SSH_KNOWN_HOSTS` | `ssh.example.com ssh-ed25519 AAAA…` (printed by bootstrap) |
| `PRODUCTION_HOST` | `shop.example.com` |
| `PREVIEW_DOMAIN` | `example.com` (previews on `pr-<n>-<app>.example.com`) |
| `CLOUDFLARE_ZONE_ID`, `CLOUDFLARE_ACCOUNT_ID`, `TUNNEL_ID` | from the dashboard |
| `PREVIEW_DB` | optional: `true`/`false`; default true when the app has `migrate` or `seed` |
| `APP_VOLUMES` | optional: `shop-uploads:/data/uploads` (previews get throwaway volumes) |
| `RESTORE_DRILL_DATABASES` | optional, **repository** variable: `shop,fleet`: the quarterly drill restores them for real |

Secrets (per environment): `SSH_PRIVATE_KEY` (the file `deploy`), `CF_ACCESS_CLIENT_ID`, `CF_ACCESS_CLIENT_SECRET`,
and in `preview` `DEPLOY_TOKEN`: a Cloudflare API token with **Zone → DNS → Edit** for the zone and **Account →
Access: Apps and Policies → Read**. Production needs no API token.

## 5. Test it

Open a pull request: a preview link appears; opening it asks for your sign-in; `pr-<n>-<app>` exists in DNS and a
database `<app>_pr_<n>` on the VM. Merge, release: `<app>-blue` goes live. Release again: `<app>-green`, and blue
keeps running. Press Rollback: blue again within seconds. Close the pull request: DNS record, container and database
are gone. Run *Restore drill* by hand: the issue gets row counts.

## Good to know

- The user `deploy` is in the `docker` group, which is as strong as root on that VM. It only comes in through Access
  with the service token and a pinned host key; keep the Access application service-token-only.
- Several repositories can share one VM if their app names differ (containers, sites and databases carry the name).
- `docker compose` with `${VAR:?}` fails for every command when one variable is empty: the compose file here only
  uses env files.
- restic runs in a container: its SSH files must be root-owned, mode 600, and its config says `UpdateHostKeys no`
  because the folder is mounted read-only. On a Storage Box, the repository path after the colon is relative.
