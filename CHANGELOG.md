# Changelog

Every version of the paved road, newest first. An app repository made from the template gets this file too, so a
template update pull request shows here what changed and why. The course (`docs/course/`, in the template repository)
has a lesson per version.

## v0.17.4: a one-person repository can merge, and previews with a database start
- `infra/github-settings.sh` with `REVIEWERS=0` now also turns off "approval of the most recent push" and "extra
  approval for unattributed changes" on `main`. Before, only the approval count went to 0, while those two rules
  still waited for someone other than the author: every pull request stayed blocked ("the base branch policy
  prohibits the merge"). Fix an existing repository by running the script again with the same settings.
- vm-docker-tunnel: a preview with a database never started. The remote script reaches the VM on stdin
  (`bash -s`), and `paved-road-db` (which runs `docker exec -i ... psql`) read the rest of it: migrations and seed
  ran, the container and its Caddy site did not, bash still ended with 0, and the check then waited for an app that
  was never started ("no answer"). Every command in a remote script that could read stdin now gets `</dev/null`.
- vm-docker-tunnel: the repository variable `PRODUCTION_CHECK=vm` makes the release check production on the VM,
  through Caddy with the production host name (new adapter command `check_live`), and skip the public header check.
  For a zone where Cloudflare challenges GitHub's runners: Bot Fight Mode cannot be skipped on the free plan, so the
  public check always failed although the app was live. Without the variable nothing changes.
- vm-docker-tunnel: after a release the previous colour is stopped instead of left running (rollback starts it
  again; a rollback stops the colour it moves away from). A running old version kept doing its background work (a
  scheduled sync, a queue worker) against the production database with the old code, undoing what the new version
  had fixed.

## v0.17.3: an hourly monitor, and Dependabot finds the Dockerfiles
- The production health check (`monitor.yml`) runs every hour instead of every 15 minutes. Every 15 minutes cost
  about 2,900 GitHub Actions minutes a month (each run counts as at least one minute), more than GitHub Free (2,000)
  or Team (3,000) include for private repositories; hourly costs about 720. The cloud's own availability test
  (Azure Monitor, Cloud Monitoring, the platform's alerts) stays the real alarm.
- Dependabot's Docker check looks in the root, `app/`, `apps/*` and `templates/`, not only in the root. A copy whose
  Dockerfile is not in the root (and the template itself) failed with "No Dockerfiles nor Kubernetes YAML found".

## v0.17.2: the AI review moves to `tools/ai-review`
- The reviewer's code moved from `.github/ai-review` to `tools/ai-review`. GitHub refuses a Dependabot pull request
  that changes files under `.github/` unless it comes from the GitHub Actions updater, so the reviewer's packages
  never got their updates: the monthly check failed with "The request contains invalid or unauthorized changes".
- `ai-review.yml` still reads the old place from a base branch that has not moved yet, so the pull request that
  brings this change in is reviewed by the base branch's reviewer as before.
- `tools/ai-review/` is protected like `.github/`: the reviewer owns it in `CODEOWNERS`, and the AI fix refuses
  changes to it.

## v0.17.1: health checks through Cloudflare Access
- The checks GitHub runs against production (release: health and security headers; the monitor) send an Access
  service token when the repository secrets `HEALTH_ACCESS_CLIENT_ID` and `HEALTH_ACCESS_CLIENT_SECRET` exist, via
  `.github/deploy/health-curl.sh` (headers on stdin, never on the command line). An Access application on only the
  health path lets that token in, so production no longer needs a public Bypass. Without the secrets nothing changes.
- Behind Access the security-header check reads the headers of the health path, the only page the token reaches.

## v0.17.0: a server with no open ports (vm-docker-tunnel)
- New target `vm-docker-tunnel`: one Linux VM that accepts no connection from the internet. People and deploys come
  in through a Cloudflare Tunnel behind Cloudflare Access; CI's SSH goes through `cloudflared access ssh` with an
  Access service token (new secrets `CF_ACCESS_CLIENT_ID`, `CF_ACCESS_CLIENT_SECRET`, passed by name) and a pinned
  host key. Set-up: `infra/vm-docker-tunnel/` (checklist, `bootstrap.sh`, compose file, root-owned helpers).
- Blue/green per app: `<app>-blue` and `<app>-green` on a private Docker network behind Caddy; the candidate is
  checked from inside the network, promote rewrites the app's Caddy site and reloads it, rollback flips back in
  seconds. Images are streamed over SSH, or pulled by digest from `REGISTRY_IMAGE`.
- `apps.yml` `migrate` runs once with the new image before stage. Both colours share the database, so the adapter
  refuses to migrate when `db-guard.yml` is missing (`DB_GUARD=off` to override).
- Previews on `pr-<n>-<app>.<PREVIEW_DOMAIN>` (one level: the free certificate covers it). The adapter adds the
  DNS record to the tunnel only after it has found an Access application that covers the name (fail closed, unless
  `PREVIEW_PUBLIC=true`); the tunnel's catch-all goes to Caddy, so CI never edits the tunnel. With a database, each
  preview gets `<app>_pr_<n>` in the shared Postgres, migrated and seeded, dropped when the pull request closes,
  through a root-owned script: GitHub never holds the Postgres superuser password.
- Nightly `pg_dump` and restic off-site backup on the VM. The quarterly restore drill can restore for real: with
  `RESTORE_DRILL_DATABASES`, the VM restores the latest snapshot into a scratch database and the row counts go on
  the drill issue. The restic password stays on the VM.
- The SSH code of `vm-docker` moved to `.github/deploy/ssh.sh`, shared by both VM adapters (no change in
  behaviour). The stubbed adapter test covers a full vm-docker-tunnel cycle. Course lesson 15.

## v0.16.0: several apps in one repository
- Optional `apps.yml` in the repository root lists the apps of a monorepo: folder, Dockerfile, build context and
  stage, port, health path, kind, CI command, and an optional `migrate` command (with its own Dockerfile stage) and
  `seed`. Without the file nothing changes: one app in `APP_DIR`.
- CI, Preview, Release and Rollback run once per app (a job matrix). A pull request checks and previews only the apps
  it changes; `shared` paths (a UI package, the lock file) rebuild all of them. `CI · all apps` is the one check to
  require: `infra/github-settings.sh` switches to it when `apps.yml` exists.
- Release takes the apps changed since their own last release, or the ones named in the new **apps** input. Each app
  is released in its own job and tagged `release-<app>-<n>`; one failing app does not stop or touch the others.
  Rollback has an **app** input. Four eyes compares against each app's own last tag. The monthly report counts
  releases per app.
- Variables per app: `<APP>_<NAME>` (e.g. `SHOP_PRODUCTION_HOST`) wins over `<NAME>`. Adapters get `APP_JSON`,
  `app_field`, and an optional `migrate` command; `build.sh` reads `DOCKERFILE`, `BUILD_CONTEXT`, `BUILD_TARGET`
  and `MIGRATE_TARGET`.
- With one app, each workflow has one extra short job ("Which apps", a few seconds); the checks keep their names.
- New Copier question `apps` (names, comma-separated) writes a starting `apps.yml`. New example `examples/two-apps`,
  tested by the template's self-test. Course lesson 14.

## v0.15.0: websites on Cloudflare Workers
- New target `cloudflare-workers`, for a website with a small server part in the same Worker (a contact form,
  redirects, security headers, KV or email bindings). Previews and the release candidate are Worker versions with an
  alias, behind Cloudflare Access; a release gives the checked version 100% of traffic, and rollback goes back to a
  version Cloudflare keeps. Set-up checklist `infra/cloudflare-workers/`.
- The Worker is bundled in the build job without credentials (`build/worker`), and the deploy job uploads that bundle
  with `--no-bundle`: no build step of a pull request runs next to the token. The secret scan now covers all of
  `build/`, so the bundle too. New optional variable `WRANGLER_CONFIG`; `kind.sh target` prints `DEPLOY_TARGET`.
- `github-settings.sh` with `REVIEWERS=0` (a one-person team) also turns off code-owner review, which otherwise
  still blocked the only maintainer's own pipeline changes.

## v0.14.0: official AI agents only
- Only official AI agent apps change code (Claude, Codex, Copilot, Gemini and Jules, Devin, Cursor, Amazon Q), each
  under its own name. The `@kimi`, `@deepseek`, ... mentions and the AI fix with other models (v0.12.0/v0.13.0) are
  removed again: a model without an official app should not commit as the Claude App. Kimi, DeepSeek and the others
  still review, labelled by name.
- Monthly report: approvals by bots and AI agents no longer count as four eyes; a column and a total show which
  changes an AI agent opened (extend with `AI_AGENT_LOGINS`).
- The AI fix skips pull requests opened by a bot or an AI agent app: that agent fixes its own work.
- New guide `docs/ai-agents.md`: which official agents exist, how to turn them on, and how the road keeps them in line.

## v0.13.0: @kimi and other assistants in comments
- `claude.yml` (now "AI assistant") answers `@claude`, `@kimi`, `@deepseek`, `@glm`, `@qwen`, `@minimax` and
  `@openrouter`: the same agent and limits, with that provider's model. Keys are the review's secrets; models come
  from the variable `AI_AGENT_MODELS`. An assistant that is not set up says what to add.
- The model choice is one shared action (`.github/actions/ai-model`), used by the assistant and the AI fix, always
  loaded from the default branch. The AI fix also accepts the provider's own secret.

## v0.12.0: any AI model
- AI review and overview: named providers **Kimi (Moonshot), DeepSeek, GLM (Z.ai), Qwen, MiniMax, Grok (xAI), Groq,
  OpenRouter, Together and Fireworks**, each with its own key, so several review side by side next to Claude, GPT,
  Gemini, Mistral, Azure and self-hosted models. `<PREFIX>_BASE_URL` changes the region. Answers of reasoning models
  (thinking before the JSON) are handled.
- AI fix: `AI_FIX_PROVIDER` = `kimi`, `deepseek`, `glm`, `qwen`, `minimax`, `openrouter` or `custom` runs the fix with
  that provider's Anthropic-compatible endpoint (secret `AI_FIX_API_KEY`, variable `AI_FIX_MODEL`). The comment and
  the commit name the model.

## v0.11.0: apps on platforms, a change overview, and AI fixes
- **Change overview:** the AI review comment now opens with what the pull request changes, in plain language: what
  changes for users, which parts, what could go wrong, how to test it on the preview. Any model in `AI_REVIEW_MODELS`.
- **AI fix** (`ai-fix.yml`, off until `AI_FIX=true`): when CI, Security or Database changes fails on a pull request,
  Claude fixes the cause and the workflow pushes one commit with a comment: what went wrong, why, the change per
  file, why it fixes it, the diff. Claude only reads and edits (no commands, so no pull request code runs next to
  the job's secrets); the checks re-run on the commit. The workflow refuses changes to pipeline paths and diffs that
  contain a credential, allows `AI_FIX_MAX` attempts (default 2), and never runs for forks or Dependabot.
- New targets `render` and `fly` for apps in a container: the scanned image by digest, the platform's health-gated
  switch, automatic rollback when the check after the switch fails. Set-up: `infra/render/`, `infra/fly/`.
- Vercel for full apps: `DEPLOY_KIND=source` uploads the approved commit and Vercel builds it with its own settings.
- `PREVIEWS=platform` lets the platform's Git integration make previews (production stays with the pipeline);
  `PREVIEWS=off` turns previews off.
- New secret `REGISTRY_PASSWORD` for pushing to an outside registry; `discard` gets `LIVE`.
- The stubbed adapter test is now `.github/deploy/test/platform-adapters.sh` and covers all five platform set-ups.
- Course lesson 12 extended, lesson 13 added.

## v0.10.0: websites on Vercel and Cloudflare Pages
- New targets `vercel` and `cloudflare-pages` for static websites. The road keeps the checks, reviews, four-eyes
  release, release tags and evidence; the platform does the hosting, previews and rollback. Exactly the files that
  passed the checks are deployed: nothing is rebuilt on the platform.
- `.github/deploy/build.sh` builds a container image or a site, in the job without credentials; each adapter's `kind`
  file says which. Sites get `version.json`, which the checks read instead of `/health`.
- The required check *Container image · build and scan* is now **What goes live · build and scan** (it builds and
  scans a site for site targets). Copies made before v0.10.0: run `infra/github-settings.sh` again after updating.
- New secret `PROTECTION_BYPASS_SECRET`, so the checks can reach protected previews.
- Set-up checklists `infra/vercel/` and `infra/cloudflare-pages/`, `examples/hello-site`, a stubbed full-cycle test
  of both adapters (`.github/deploy/test/platform-adapters.sh`), and course lesson 12.

## v0.9.1: fixes from the code review
- Database guard: rollback methods and sections (EF Core `Down()`, Alembic `downgrade()`, Rails `def down`, goose and
  dbmate down sections) are no longer read as contract steps; `DROP NOT NULL` passes as an expand step.
- New-package guard: npm aliases check the package really installed; `pyproject.toml` reads only dependency lists
  (and Poetry and PDM tables), never tool settings or authors; `DEPS_ALLOW` matches NuGet and PyPI names in any case.
- Azure: `setup.sh` writes `settings.env` only after you confirm, adopts an installation from before v0.7.0 by
  replacing its hand-made role assignments, and the Bicep declares the Consumption workload profile. The drift check
  ignores values what-if cannot evaluate before deploying.
- Cloud Run: the budget step enables its API and no longer stops the set-up when it fails.
- `github-settings.sh` warns when a repository has no `CODEOWNERS`; `infra/README.md` explains Copier for existing apps.
- `templates/Dockerfile.node`: the runtime image no longer contains npm, corepack or yarn (35 known vulnerabilities
  the template CI found), and starts with `node` directly. Change `server.js` to your app's start file.

## v0.9.0: clarity
- `AGENTS.md` is the one rules file for every AI tool and the AI review (now its default); `CLAUDE.md` imports it.
- `docs/pipeline.md`: the guide for teams working in a copy. New copies get their own short `README.md`.
- Index pages for `infra/` and `docs/runbooks/`; a rewritten template README.
- `examples/hello-node`: the smallest app on the road. The template's own CI builds, scans and starts it, and
  *Template self-test* checks the scripts, Bicep and a Copier copy (template repository only).

## v0.8.3: open source
- The template is public. Adds `SECURITY.md` (private vulnerability reporting) and `CONTRIBUTING.md`; the README
  says so. Client copies stay private by default.

## v0.8.2: more findings from the first CI run
- The Semgrep step works in its `sh`-only container again; Dependabot waits a week before proposing a release
  (cooldown); `claude.yml` no longer persists checkout credentials and documents why its comment trigger is safe.

## v0.8.1: the road's own checks on its own changes
- Findings from the first pull request run of the new version, fixed: unused loop variables and quoting in workflow
  scripts (actionlint/shellcheck), a regular expression built from a variable (Semgrep), an explicit non-root `USER`
  in the .NET Dockerfile template (Trivy), and a recorded false positive for a course exercise (`.gitleaksignore`).

## v0.8.0: evidence for management
- `report.yml` builds a monthly evidence report from GitHub's own records (release tags, reviews, workflow runs,
  labelled issues), posts it as an issue and keeps the file for 400 days. Run it by hand for any month.

## v0.7.0: infrastructure as code
- Azure resources are described in `infra/azure-container-apps/preview.bicep` and `prod.bicep`, with the values in
  `settings.env` (committed, no secrets). `apply.sh` deploys them; `WHAT_IF=1` shows what would change.
- `setup.sh` now writes `settings.env`, runs `apply.sh`, and keeps only what the files cannot hold (the first app, Entra).
  It is safe to run again.
- Weekly *Infrastructure drift* workflow, per environment with its own identity; opens an issue on differences.
- Previews get their own Log Analytics workspace (`log-<app>-preview`, 30 days).
- **For apps set up before v0.7.0:** run `setup.sh` once (it writes `settings.env` and adopts the existing resources),
  after `WHAT_IF=1 ./apply.sh` to see the differences: the preview environment moves to its own log workspace. Set the
  production variables `PREVIEW_GH_PRINCIPAL_ID` and `PREVIEW_PULL_PRINCIPAL_ID` it prints.

## v0.6.0: database changes that never break a rollback
- New required check *Database changes (expand first)*: migration files may only add; drop, rename, type changes,
  `NOT NULL` and truncate need the label `db-contract`. Knows SQL, EF Core, Django, Rails and Alembic.
- Runbook `docs/runbooks/database-changes.md` (expand, migrate, contract). `github-settings.sh` creates the labels.
- Fix: the guard tests in `security.yml` now run with a file pattern (Node does not accept a folder).

## v0.5.0: running in production
- Azure set-up: alerts on server errors and restarts (mail to `ALERT_EMAIL`, now required), log retention
  (`LOG_RETENTION_DAYS`, default 90), monthly budgets per resource group (`BUDGET_PROD`, `BUDGET_PREVIEW`).
- Google Cloud set-up: optional budgets (`BILLING_ACCOUNT`, `BUDGET`).
- Runbooks in `docs/runbooks/`: alerts, incident procedure, backups and restore drill; an *Incident* issue template.
- `restore-drill.yml` opens a restore drill issue every quarter.

## v0.4.0: template updates without lock-in
- Client copies are made with Copier (`infra/new-repo.sh`), which records the template version in `.copier-answers.yml`.
- `infra/update-from-template.sh` brings a newer version into an app repository as a pull request; conflicts show as
  markers on the branch.
- `CODEOWNERS` is filled in from the answers (client owner, reviewer, security reviewer).

## v0.3.0: AI guardrails
- Claude Code rules for laptops (`templates/claude/managed-settings.json`, via Intune) and for the repository
  (`.claude/settings.json`).
- New required check: every npm, PyPI or NuGet package a pull request adds must exist and be older than `MIN_AGE_DAYS`.
- Sensitive paths (auth, login, permissions, payments, billing, personal data) need the security reviewer.
- The pull request template asks which parts AI wrote.

## v0.2.0: course foundations
- Lessons 1 to 5 in `docs/course/` (template repository only).

## v0.1.0: first version
- Checks on every pull request, previews behind sign-in, approved blue/green releases with protected release tags,
  rollback, monitoring; adapters for Azure Container Apps, Google Cloud Run and a VM with Docker.
