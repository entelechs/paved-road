# Infrastructure and set-up

Scripts you run by hand, a few times in an app's life. The pipeline itself never runs them.

| Script | When | Who |
|---|---|---|
| [`new-repo.sh`](new-repo.sh) | a new app: creates the client's own repository from the template (template repository only) | whoever sets up the app |
| [`github-settings.sh`](github-settings.sh) | after creating the repository, and whenever the rules change: reviews, required checks, environments, labels | a repository admin |
| [`azure-container-apps/setup.sh`](azure-container-apps/setup.sh) | once, to host on Azure: writes `settings.env`, runs `apply.sh`, creates the app and the preview sign-in | Owner of the subscription |
| [`azure-container-apps/apply.sh`](azure-container-apps/apply.sh) | after a merged change to the `.bicep` files or `settings.env`; `WHAT_IF=1` shows the changes first | Owner of the subscription |
| [`google-cloud-run/setup.sh`](google-cloud-run/setup.sh) | once, to host on Google Cloud Run | Owner of both projects |
| [`vm-docker/bootstrap.sh`](vm-docker/bootstrap.sh) | once per server, to host on a Linux VM with Docker | the server's admin |
| [`vm-docker-tunnel/README.md`](vm-docker-tunnel/README.md) | once per server, to host on a VM with no open ports (Cloudflare Tunnel and Access), optionally with a shared Postgres and restic backups; `bootstrap.sh` does the server part | the server's and the Cloudflare admin |
| [`vercel/README.md`](vercel/README.md) | once, to host a static website on Vercel (a checklist, no script) | the client's Vercel team owner |
| [`cloudflare-pages/README.md`](cloudflare-pages/README.md) | once, to host a static website on Cloudflare Pages (a checklist) | the client's Cloudflare admin |
| [`cloudflare-workers/README.md`](cloudflare-workers/README.md) | once, to host a website with a Worker (forms, redirects, bindings) on Cloudflare Workers (a checklist) | the client's Cloudflare admin |
| [`render/README.md`](render/README.md) | once, to run an app on Render (a checklist) | the client's Render workspace owner |
| [`fly/README.md`](fly/README.md) | once, to run an app on Fly.io (a checklist) | the client's Fly.io organization owner |
| [`update-from-template.sh`](update-from-template.sh) | when a newer template version matters: opens a pull request with it | a developer |

```mermaid
flowchart LR
  N[new-repo.sh] --> G[github-settings.sh] --> P{Provider}
  P --> A[azure-container-apps/setup.sh]
  P --> C[google-cloud-run/setup.sh]
  P --> V[vm-docker/bootstrap.sh,<br/>vm-docker-tunnel/]
  P --> W[vercel, cloudflare-pages,<br/>render or fly checklist]
  A & C & V & W --> F[First pull request]
  A -.later changes.-> AP[apply.sh]
  F -.newer template.-> U[update-from-template.sh]
```

**Adding the road to an existing app:** run Copier into its repository, on a branch:
`copier copy --vcs-ref <latest v* tag> gh:entelechs/paved-road .` It asks the same questions as `new-repo.sh`, fills
in `.github/CODEOWNERS`, and records the version, so later updates work. Then `github-settings.sh` and a provider.
Copying the files by hand misses `CODEOWNERS`, which Copier writes from a template.

Each set-up script lists at the top exactly what it creates, and prints the GitHub variables to set (or sets them with
`SET_GH_VARS=1`). Read it before you run it.
