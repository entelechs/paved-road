# Deploy adapters

The workflows never talk to a cloud directly. They call `run.sh <command>`, which loads the adapter named by the
variable `DEPLOY_TARGET`. Switching provider = another adapter + its set-up script; the workflows stay the same.

| `DEPLOY_TARGET` | Runs on | Preview sign-in | Blue/green via | Set-up |
|---|---|---|---|---|
| `azure-container-apps` | Azure Container Apps | Entra ID (Easy Auth) | revisions + traffic weights | `infra/azure-container-apps/setup.sh` |
| `google-cloud-run` | Google Cloud Run | IAP (Google/Workspace accounts) | `--no-traffic` revisions + tags | `infra/google-cloud-run/setup.sh` |
| `vm-docker` | any Linux VM with Docker + Caddy, over SSH (Hetzner, DigitalOcean, Azure/AWS VM, on-premises) | Caddy `forward_auth` (e.g. oauth2-proxy) | one container per release, Caddy switch | `infra/vm-docker/bootstrap.sh` |
| `vm-docker-tunnel` | a Linux VM with **no open ports**: Cloudflare Tunnel in, SSH through Cloudflare Access; optional shared Postgres with a database per preview, restic backups | Cloudflare Access (checked before a preview gets its address) | `<app>-blue`/`<app>-green`, Caddy reload | `infra/vm-docker-tunnel/` |
| `vercel` | Vercel, static sites | Vercel Authentication | production deployment without the domain, then `vercel promote` | `infra/vercel/README.md` |
| `cloudflare-pages` | Cloudflare Pages, static sites | Cloudflare Access | a `release-candidate` branch deployment, then the same files to `main` | `infra/cloudflare-pages/README.md` |
| `cloudflare-workers` | Cloudflare Workers with static assets: a site plus a small server part | Cloudflare Access | a version with the alias `release-candidate`, then `versions deploy` at 100% | `infra/cloudflare-workers/README.md` |
| `render` | Render, apps in a container (image-backed web service) | none (public; or `PREVIEWS=off`) | Render deploys the digest and switches after `/health` | `infra/render/README.md` |
| `fly` | Fly.io, apps in a container | none (public; or `PREVIEWS=off`) | `fly deploy --strategy bluegreen` | `infra/fly/README.md` |

## Containers and sites

Each adapter folder has a file `kind` that lists what it can deploy, the default first (missing = `container`). The
variable `DEPLOY_KIND` picks another one the adapter lists. `build.sh` builds it in a job without credentials:

| Kind | What `build.sh` makes | Used by |
|---|---|---|
| `container` | the image `app:local`, scanned and pushed by digest | Azure, Cloud Run, VM, Render, Fly.io |
| `site` | static files in `build/site`, plus `version.json` with the commit (Workers: also the bundled Worker in `build/worker`) | Vercel, Cloudflare Pages, Cloudflare Workers |
| `source` | the committed files of `APP_DIR` in `build/source`; the platform builds them with its own settings | Vercel (`DEPLOY_KIND=source`) |

Platforms that switch traffic during `stage` themselves (Render, Fly.io) record the live version first, do nothing in
`promote`, and go back to `LIVE` in `discard` when the checks after the switch fail. `kind.sh health-path` tells the checks where the version is: `/health` for
containers, `/version.json` for sites (override with the variable `HEALTH_PATH`). For a site adapter, `push` returns the
folder and `IMAGE` is that folder in every later command.

## The contract

Every adapter is one file, `<target>/adapter.sh`, that defines these bash functions. `lib.sh` gives it `var NAME`,
`need NAME`, `out key value`, `log`, `die`, `wait_health URL`, `app_field NAME`, and `$APP`, `$PORT`, `$PREVIEW_NAME`,
`$HEALTH_PATH`. With several apps (`apps.yml`) the workflows run every command once per app and pass its entry as
`APP_JSON`: `$APP` is then the app's name, `var NAME` reads `<APP>_NAME` first, and `app_field migrate` (or `seed`)
gives that field. Use `$APP` in every resource name, so apps never touch each other.
An adapter whose previews are protected sets `HEALTH_CURL_ARGS` (for example a bypass header) for the checks.

| Command | Input (env) | Output (`out`) | Must |
|---|---|---|---|
| `cmd_push` | local image `app:local`, `VERSION`, `PR` (previews) | `image` | make the image available to the provider |
| `cmd_preview_up` | `IMAGE`, `PR` | `url` | create or update; behind sign-in unless `PREVIEW_PUBLIC=true`; `/health` reachable |
| `cmd_check_preview` | `URL` | | default in lib.sh: `/health` reports `VERSION` |
| `cmd_preview_down` | `PR` | | delete preview and its images; succeed if already gone |
| `cmd_stage` | `IMAGE` | `live`, `candidate`, `candidate_url` | start next to live with **no traffic**; live keeps running |
| `cmd_check_candidate` | `CANDIDATE`, `CANDIDATE_URL` | | default: `/health` on `candidate_url` |
| `cmd_promote` | `CANDIDATE`, `LIVE` | | all traffic to candidate; keep `LIVE` running |
| `cmd_discard` | `CANDIDATE` | | stop the failed candidate |
| `cmd_rollback` | `TARGET` (empty = previous) | `from`, `to` | traffic back within seconds, no rebuild |
| `cmd_cleanup` | `CANDIDATE`, `LIVE` | | keep these two, stop older ones |
| `cmd_live_url` | | `url` | default: variable `PRODUCTION_URL` |
| `cmd_migrate` | `IMAGE`, `MIGRATE_IMAGE` | | optional (`apps.yml` `migrate`): run the command once, before `stage`; default: fail with a clear message |

`build.sh` builds `app-migrate:local` next to `app:local` when the app has `migrate.target`; `push` then also returns
`migrate_image`.

The app side of the contract is in `templates/health.md`: a container on `$PORT`, `GET /health` with the version.

## Settings and secrets

- Variables: `toJSON(vars)` reaches the adapter as `VARS_JSON`; read them with `var`/`need`. Put provider settings in
  the GitHub **environments** `preview` and `production` (environment values win over repository values), so the
  preview job never sees production settings.
- Secrets are passed by name only. The workflows pass `SSH_PRIVATE_KEY`, `CF_ACCESS_CLIENT_ID` and
  `CF_ACCESS_CLIENT_SECRET` (a Cloudflare Access service token, for SSH through a tunnel), `PREVIEW_AUTH_CLIENT_SECRET`,
  `DEPLOY_TOKEN` (a generic API token for providers that use one), `REGISTRY_PASSWORD` (push to an outside registry)
  and `PROTECTION_BYPASS_SECRET` (lets the checks past preview protection). A new secret = one line in the workflows' `env:`.
- Cloud logins are OIDC (`.github/actions/provider-login`): no cloud passwords in GitHub.

## Adding a provider (e.g. Netlify, Fly.io, DigitalOcean App Platform, AWS, Kubernetes)

1. Copy the closest adapter (`vm-docker` for containers, `vercel` for sites) and implement the eleven commands. For
   a site platform, keep the file `kind` with `site`. Extend `test/platform-adapters.sh` with a stubbed full cycle. Keep the rules above: stage without
   traffic, the previous version stays running, idempotent preview commands, nothing from the PR is executed.
2. If its login is an action (OIDC), add a conditional step to `.github/actions/provider-login/action.yml`. If it
   uses a token, read `$DEPLOY_TOKEN`.
3. A set-up script in `infra/my-target/` that creates the resources and prints the variables per environment.
4. Test it on a throwaway repository: open a PR (preview appears, link, locked), merge, release, break `/health` in
   a second release (automatic rollback), press Rollback, close the PR (preview gone).

## Security model

- Preview jobs take `run.sh`, the adapters and the login action from the **base branch**: a pull request cannot
  change how it is deployed. The PR's image is built in a job without any credentials.
- Preview and production use different identities, trusted only for their GitHub environment.
- `production` deploys only from `main`, and only `RELEASE_APPROVERS` can start a release or rollback.
