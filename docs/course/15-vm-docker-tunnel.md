# 15. A server with no open ports

**Tag:** v0.17.0 · **Files:** `.github/deploy/vm-docker-tunnel/adapter.sh`, `.github/deploy/ssh.sh`,
`infra/vm-docker-tunnel/`, `.github/workflows/restore-drill.yml`

## Why close every port

A VM with port 443 open answers everyone on the internet: scanners, bots, whoever finds a weak spot first. A VM with
port 22 open also needs the right people to keep its SSH safe. The `vm-docker` target accepts that, with Caddy and a
firewall rule for SSH.

A Cloudflare Tunnel turns it around. A small program on the VM, `cloudflared`, opens a connection *out* to
Cloudflare, and all traffic comes back through it. The firewall can then drop every incoming connection. Cloudflare
Access sits in front: nobody reaches the apps, the previews or SSH without signing in, or, for GitHub, without a
service token.

```mermaid
sequenceDiagram
  participant G as GitHub Actions
  participant A as Cloudflare Access
  participant V as VM (cloudflared → sshd, Caddy)
  G->>A: ssh deploy@ssh.example.com (service token)
  A->>V: through the tunnel the VM opened
  V-->>G: the pinned host key, then the deploy commands
```

## Blue and green behind Caddy

Each app runs twice: `shop-blue` and `shop-green`. Only one gets traffic. A release starts the new version in the
idle colour, checks it from inside the Docker network (no way past Access needed), and then rewrites one Caddy file
and reloads Caddy. Requests in flight finish on the old colour. The old colour keeps running, so a rollback is the
same reload in the other direction: seconds, no rebuild.

## One database, two versions: why db-guard matters more here

Blue and green use the same database. When green migrates it, blue is still serving, and after a rollback blue is
live again on the migrated database. So a migration may only add (lesson 9). On this target the adapter refuses to
run `migrate` when the *Database changes* check is missing from the repository.

## Previews with their own data

A preview of `shop` for pull request 12 lives on `pr-12-shop.example.com`, one level under the domain, because the
free Cloudflare certificate covers exactly that level. If the app has a database, the preview gets its own:
`shop_pr_12`, migrated and filled with sample data by the app's `seed` command, and dropped when the pull request
closes.

Two rules keep this safe:

- **Fail closed.** The adapter adds the preview's DNS record only after it has found an Access application that
  covers the name (one wildcard application, `pr-*.example.com`). Forget that application and the preview never
  gets an address, instead of being public.
- **No superuser in GitHub.** Creating and dropping databases needs the Postgres superuser. That stays on the VM: a
  root-owned script does it, and the user `deploy` may only start that script with `sudo`, for preview databases.

## Backups you have actually restored

The VM dumps every database each night and sends the dumps, encrypted, to off-site storage with restic. Lesson 8
said a backup counts only once it has been restored. With `RESTORE_DRILL_DATABASES` set, the quarterly drill does
that: the VM restores the latest snapshot into a scratch database, counts the rows per table, drops it again, and the
counts appear on the drill issue. The restic password never leaves the VM.

## Exercises

1. Close a pull request and check on the VM that `docker ps`, `/etc/paved-road/caddy/sites/` and `psql -l` no longer
   show its preview. Which three things did `preview_down` remove, and which one lives at Cloudflare?
2. Rename the Access application for `pr-*` to something else and push to a pull request. What does the preview job
   say, and why is that better than a working link?
3. Release twice, then run Rollback. Which colour is live, and which container did the second release replace?
4. Write a migration that drops a column and open a pull request. Which check stops it, and why would blue break
   after a rollback if it did not?
