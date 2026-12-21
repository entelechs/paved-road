<div align="center">

# Paved road

**A safe route from code change to production, for any app, any stack, any cloud.**<br/>
Checks, previews, approved releases, rollback in seconds, and guardrails for AI-written code.<br/>
Each team owns its copy. No lock-in.

[![License: MIT](https://img.shields.io/github/license/entelechs/paved-road?color=1F3A9C)](LICENSE)
[![Version](https://img.shields.io/github/v/tag/entelechs/paved-road?sort=semver&label=version&color=0590F5)](CHANGELOG.md)
[![Template self-test](https://github.com/entelechs/paved-road/actions/workflows/template-selftest.yml/badge.svg)](https://github.com/entelechs/paved-road/actions/workflows/template-selftest.yml)

[Quick start](#quick-start) · [How it works](#how-it-works) · [Course](docs/course/README.md) · [Docs](#documentation) · [Contributing](CONTRIBUTING.md)

</div>

---

Every change takes the same road. Nothing reaches production without passing it, and anything that does can be
undone in seconds.

```mermaid
flowchart LR
  A[Change] --> B[Pull request]
  B --> C{Automatic<br/>checks}
  C -->|green| D[Preview<br/>behind sign-in]
  D --> E{Human<br/>review}
  E -->|approved| F[Main]
  F --> G[Release<br/>by an approver]
  G --> H[Blue/green<br/>switch]
  H --> I[Live and<br/>monitored]
  I -.->|one click| J[Rollback]
```

## Why

Small teams ship web apps with the same risks as large ones, and fewer people to catch mistakes. AI assistants make
the code faster to write and faster to get wrong. The paved road gives every app the safety a mature platform team
would build, as plain GitHub Actions in the team's own accounts:

- **Safe by default.** Fourteen layers of checks, from secrets in the history to images running as root. Nobody can
  skip them by accident, and nobody can release their own code alone.
- **Built for AI-written code.** Invented or brand-new packages are rejected, sensitive code needs a named reviewer,
  and the same Claude Code rules apply on every laptop and in the repository.
- **Undo in seconds.** The previous version keeps running after every release, and the database rules keep it able
  to run.
- **Yours.** The client's GitHub, the client's cloud, an MIT-licensed copy. Nothing calls back to us.

## What you get

| Feature | What it does |
|---|---|
| **Checks on every pull request** | Tests, image scan, secrets, vulnerable or invented packages, unsafe database changes, OWASP patterns, workflow security and an AI review. |
| **An overview of every change** | In plain language: what changes for users, which parts, what could go wrong, how to test it on the preview. For the person who approves. |
| **Failing checks fixed by AI** | When a check fails, Claude finds the cause, pushes one fix and explains what went wrong, why, and what it changed. Pipeline files are off limits; a person still approves. |
| **Any AI model for reviews** | Claude, GPT, Gemini, Kimi, DeepSeek, GLM, Qwen, Grok, Mistral, Azure, OpenRouter or your own self-hosted model, several side by side. No lock-in to one AI vendor. |
| **Official AI agents, under their own name** | Claude, Codex, Copilot, Gemini and Jules, Devin, Cursor or Amazon Q can work on pull requests through their own GitHub App. The same checks, code owners and human approval apply to them; the monthly report shows what each did. |
| **Previews** | Every pull request gets its own copy of the app, behind company sign-in, on test data. |
| **Several apps in one repository** | An optional `apps.yml`: checks, previews, releases and rollback per app, only for the apps a change touches. |
| **Approved releases** | Approvers only, four eyes, blue/green with a health check before traffic, automatic rollback. |
| **Rollback in seconds** | The previous version keeps running, so one click puts it back. |
| **Running it** | Health checks, cloud alerts, budgets, runbooks and a weekly infrastructure drift check. |
| **Evidence** | A monthly report of releases, approvals, checks and incidents, from GitHub's own records. |
| **Any provider** | Apps on Azure Container Apps, Google Cloud Run, Render, Fly.io, Vercel or a Linux VM with Docker (also with no open ports, behind Cloudflare Tunnel); websites on Vercel or Cloudflare Pages. More via one adapter script. |
| **Updates as pull requests** | Each copy knows its template version. Newer versions arrive as a pull request, never by themselves. |
| **A course** | Fifteen lessons with diagrams and exercises, one per version of the template. |

## Quick start

You need the [GitHub CLI](https://cli.github.com), [Copier](https://copier.readthedocs.io) and the CLI of your cloud.

```bash
# 1. The client's own repository, from the latest template version, with the pull request rules applied
NEW_REPO=acme/shop CLIENT_OWNER=@acme/dev REVIEWER=@alice RELEASE_APPROVERS=alice,bob ./infra/new-repo.sh

# 2. The hosting, in the client's account (or google-cloud-run/, vm-docker/, vm-docker-tunnel/; websites: infra/vercel/, infra/cloudflare-pages/)
GH_REPO=acme/shop APP_NAME=shop ALERT_EMAIL=it@acme.example SET_GH_VARS=1 ./infra/azure-container-apps/setup.sh

# 3. In the new repository: a Dockerfile and GET /health (see templates/), then the app's facts in AGENTS.md.
#    A static website needs neither: the pipeline builds it and adds version.json.
```

Then open the first pull request: the checks run and a preview link appears. Merge, press **Release**, and set
`PRODUCTION_URL` once real users arrive. The full checklist is in [`infra/README.md`](infra/README.md).

### Which hosting?

```mermaid
flowchart TD
  Q{Does it have a server,<br/>a database or sign-in?}
  Q -->|no: a website| S{Domain already<br/>on Cloudflare?}
  S -->|yes| CF[cloudflare-pages]
  S -->|no| V[vercel]
  Q -->|yes: an app| D{Must the data stay in<br/>the client's own cloud?}
  D -->|yes| C{Which cloud?}
  C -->|Microsoft 365| AZ[azure-container-apps]
  C -->|Google Workspace| GC[google-cloud-run]
  C -->|own servers| O{Open ports<br/>allowed?}
  O -->|yes| VM[vm-docker]
  O -->|no: Cloudflare in front| VT[vm-docker-tunnel]
  D -->|no: a managed platform| P{What kind of app?}
  P -->|Next.js| VA[vercel, DEPLOY_KIND=source]
  P -->|any container| RF[render or fly]
```

| What it is | Target | Why |
|---|---|---|
| A website: marketing, documentation, a landing page, a static export | `vercel` or `cloudflare-pages` | the platform already gives fast hosting, previews and instant rollback. The road adds what it lacks: reviews, four eyes, scans, AI guardrails, release tags, evidence |
| An app whose data must stay in the client's cloud | `azure-container-apps` or `google-cloud-run` | their own tenant and contracts, blue/green by the road. The right choice for companies like Leolux |
| An app on a managed platform | `vercel` (Next.js, `DEPLOY_KIND=source`), `render` or `fly` (any container) | no cloud account to run; the platform gives scaling, previews and rollback |
| An app on the client's own servers | `vm-docker` | when they want their own machines or a fixed price, and someone patches them |
| Several apps on one server that must not be reachable from the internet | `vm-docker-tunnel` | no open ports: Cloudflare Tunnel and Access for people and deploys; blue/green with Caddy, one shared Postgres with a database per preview, restic backups and a real restore drill |

On a platform the road does less of the hosting and all of the protecting: what may go live, who approved it, proof
afterwards. The platforms do not do that on their own: connect a repository and every merge is live a minute later.

## How it works

The workflows never talk to a cloud directly. They call one script, `run.sh`, which loads the adapter for the
provider in `DEPLOY_TARGET`. Switching cloud changes the adapter, not the workflows.

```mermaid
flowchart TB
  subgraph GitHub [GitHub: the client's organisation]
    W[Workflows<br/>ci · security · preview · release · rollback]
    R[run.sh]
    W --> R
  end
  R --> A1[azure-container-apps]
  R --> A2[google-cloud-run]
  R --> A3[vm-docker · vm-docker-tunnel]
  R --> A5[vercel · cloudflare-pages]
  R -.-> A4[your adapter]
  A1 & A2 & A3 -->|OIDC, no stored passwords| CLOUD[(The client's cloud)]
  A5 -->|static files, exactly as checked| PLAT[(The client's platform account)]
```

| When | Workflow | What it does |
|---|---|---|
| Every pull request | `ci.yml` | build, lint, tests; the container image is built, scanned, started and must answer `/health` (websites: built and scanned for secrets) |
| | `security.yml` | secrets in the whole history, vulnerable dependencies, new packages exist and are 14+ days old, Semgrep, workflow security |
| | `db-guard.yml` | migrations may only add; dropping or renaming needs the `db-contract` label |
| | `ai-review.yml` | review by one or more models of any provider (Claude, GPT, Gemini, Kimi, DeepSeek, ...) against `AGENTS.md`: an overview of the change and the findings, in one comment |
| A check fails on a pull request | `ai-fix.yml` | Claude fixes the cause and explains it in a comment; at most two attempts; never pipeline files; not on pull requests an AI agent opened (`AI_FIX=true`) |
| | `preview.yml` | its own preview behind sign-in, link on the pull request, removed when it closes |
| `@claude` in a comment | `claude.yml` | Claude Code fixes or explains on the pull request branch; cannot merge or deploy. Other official agents (`@codex`, `@copilot`, ...) answer through their own app: [`docs/ai-agents.md`](docs/ai-agents.md) |
| Release button | `release.yml` | approvers only, four eyes, checks again, blue/green switch, automatic rollback, `release-<n>` tag |
| Rollback button | `rollback.yml` | traffic back to the previous version, which is still running |
| Every 15 minutes | `monitor.yml` | `/health` on production; an issue when it fails |
| Weekly | `zap.yml`, `infra-drift.yml`, Dependabot | passive security scan; cloud compared with the infrastructure files; updates as pull requests |
| Monthly | `report.yml` | the evidence report, as an issue |
| Quarterly | `restore-drill.yml` | an issue: restore the data to a copy and time it |

<details>
<summary><b>All safety controls, layer by layer</b></summary>

<br/>

Layered so that no single mistake, person, compromised dependency or pull request can put something unsafe live.

| Layer | Controls |
|---|---|
| **Code** | gitleaks over the whole history; Semgrep (OWASP Top 10); Trivy on every lock file, the Dockerfile and infrastructure files; AI review against `AGENTS.md` |
| **AI fixes** | `ai-fix.yml` may edit application code only: changes to `.github/`, `infra/`, Dockerfiles, `AGENTS.md`, `CLAUDE.md` or `.claude/` are refused by the workflow, not by the model; at most `AI_FIX_MAX` attempts; one commit per attempt with the reason and the failed run; the checks run again and a person approves |
| **AI-written code** | Claude Code rules on every laptop (`templates/claude/`, via Intune) and in the repository (`.claude/settings.json`); new packages must exist and be older than `MIN_AGE_DAYS`; sensitive paths need the security reviewer; the pull request template asks which parts AI wrote |
| **Database** | migrations may only add; drop, rename, type changes and `NOT NULL` need the `db-contract` label, so a rollback never meets a database it cannot use |
| **Image** | fixable high and critical vulnerabilities and secrets in any layer fail the build; must not run as root; must start and answer `/health`; SBOM on every pull request and release |
| **Pipeline itself** | every action pinned to a commit hash; actionlint and zizmor on every pull request; no `${{ }}` inside shell scripts; checkouts without stored credentials; read-only token by default; workflows can never approve pull requests |
| **Pull requests** | the pull request's code never runs next to a credential; deploy scripts come from the base branch; no previews for forks or Dependabot |
| **Credentials** | OIDC to the cloud; separate identities for preview and production, each trusted only for its GitHub environment; outbound traffic of credentialed jobs watched by harden-runner |
| **Review** | code-owner approval for the pipeline, hosting and sensitive code; approvals reset on new commits; the last push approved by someone else; threads resolved; optional signed commits |
| **Release** | approvers only; four eyes; checks again; the scanned image by digest; started beside the live version and checked before traffic; security headers checked; automatic rollback; optional provenance attestation |
| **Audit** | an immutable `release-<n>` tag per release (who, why, image, changes since, run link); a monthly evidence report |
| **After live** | health check every 15 minutes; cloud alerts on errors and restarts; budgets; weekly ZAP scan, CVE re-scan and drift check; Dependabot with a one-week cooldown |
| **Infrastructure** | Azure resources described in Bicep; `apply.sh` with what-if; manual changes reported weekly |
| **Recovery** | runbooks for incidents, alerts, backups and database changes; a quarterly restore drill |

Pull request rules (`infra/github-settings.sh`): `REVIEWERS` human approvals (default 1, the author never counts),
code owners required, all checks green on an up-to-date branch, squash merges only, `main` cannot be force-pushed
or deleted, `production` deploys from `main` only. Rulesets on private repositories need GitHub Team or higher.

</details>

## Who owns the code

**The client does.** Every app gets an independent copy in the client's own GitHub organisation: no fork link, no
submodule, nothing fetched from this repository at run time. The MIT license lets them keep, change and hand over
their copy without asking anyone, also after we stop working together.

This template is public, so the client's IT, an auditor or another supplier can read exactly what runs in the
pipeline before agreeing to it. The client's copy is private by default.

Improvements never arrive by themselves. Each copy records its template version in `.copier-answers.yml`; when a newer
version matters, `./infra/update-from-template.sh` opens a pull request with only the changes and their changelog.

## Learn it

The [course](docs/course/README.md) explains every part with diagrams and exercises in fifteen lessons. Each lesson is a version tag, so
you can see the road as it was (`git switch --detach v0.5.0`) or what one lesson added (`git diff v0.4.0 v0.5.0`).

| Basics | Guardrails | Running it |
|---|---|---|
| [1. Branches and pull requests](docs/course/01-branches.md) | [6. AI guardrails](docs/course/06-ai-guardrails.md) | [8. Production](docs/course/08-production.md) |
| [2. Checks](docs/course/02-checks.md) | [7. Template updates](docs/course/07-template-updates.md) | [9. Database changes](docs/course/09-database-changes.md) |
| [3. Previews](docs/course/03-previews.md) | | [10. Infrastructure as code](docs/course/10-infrastructure-as-code.md) |
| [4. Releases and rollback](docs/course/04-releases-and-rollback.md) | | [11. Evidence](docs/course/11-evidence.md) |
| [5. Security](docs/course/05-security.md) | | [12. Websites and apps on a platform](docs/course/12-websites.md) |
| | | [13. AI that explains and fixes](docs/course/13-ai-fix.md) |
| | | [14. Several apps in one repository](docs/course/14-several-apps.md) |
| | | [15. A server with no open ports](docs/course/15-vm-docker-tunnel.md) |

## Documentation

| For | Read |
|---|---|
| A team working in a copy | [`docs/pipeline.md`](docs/pipeline.md): how a change goes live, checks, release, rollback, settings |
| AI agents and the AI review | [`AGENTS.md`](AGENTS.md); [`CLAUDE.md`](CLAUDE.md) imports it |
| Setting up an app | [`infra/README.md`](infra/README.md): which script, when, by whom |
| When something is wrong | [`docs/runbooks/`](docs/runbooks/README.md): incidents, alerts, restores, database changes |
| Hosting on a platform | [`infra/vercel/`](infra/vercel/README.md), [`infra/cloudflare-pages/`](infra/cloudflare-pages/README.md), [`infra/render/`](infra/render/README.md), [`infra/fly/`](infra/fly/README.md): checklists, 10 to 15 minutes |
| Adding a cloud provider | [`.github/deploy/README.md`](.github/deploy/README.md): the eleven-command adapter contract |
| AI review with other models | [`tools/ai-review/README.md`](tools/ai-review/README.md): Anthropic, OpenAI, Google, Mistral, Azure, Kimi, DeepSeek, GLM, Qwen, MiniMax, Grok, Groq, OpenRouter, self-hosted |
| AI agents (Claude, Codex, Copilot, Gemini, ...) | [`docs/ai-agents.md`](docs/ai-agents.md): which official apps, and how the road keeps them in line |
| Laptop policy for Claude Code | [`templates/claude/README.md`](templates/claude/README.md) |
| The app's side of the contract | [`templates/health.md`](templates/health.md), [`examples/hello-node`](examples/hello-node), [`examples/hello-site`](examples/hello-site), [`examples/two-apps`](examples/two-apps) |

<details>
<summary><b>Repository map</b></summary>

```text
.github/
  workflows/          the pipeline: ci, security, db-guard, ai-review, preview, release, rollback, monitor, ...
  deploy/             run.sh, build.sh, and one adapter per provider (containers and sites)
  guardrails/         new-package and database checks, with tests
  report/             the monthly evidence report, with tests
  rulesets/           pull request and release-tag rules, applied by infra/github-settings.sh
infra/                set-up scripts; Azure as Bicep with apply.sh
tools/ai-review/      multi-model review (outside .github/, so Dependabot can update its packages)
templates/            Dockerfiles, the /health contract, Claude Code laptop policy
docs/
  pipeline.md         the guide for teams working in a copy
  runbooks/           incident, alerts, backup and restore, database changes
  course/             fifteen lessons (template repository only)
examples/             hello-node (the smallest app), hello-site (the smallest website) and two-apps (a monorepo); tested by the template
                      itself (template repository only)
AGENTS.md             rules for people and AI agents; CLAUDE.md imports it
copier.yml            how copies are made and updated (template repository only)
```

</details>

## Status

| Area | State |
|---|---|
| **Tested** | Unit tests for every script, the package check against the real npm, PyPI and NuGet registries, a Copier copy and update, both Bicep files, and the example app through the full CI on every template pull request. |
| **Not yet run on a real cloud** | Before the first production client: one test repository per provider through the checklist in [`.github/deploy/README.md`](.github/deploy/README.md). The Azure Bicep deployment and the Cloud Run sign-in steps are the most likely to need a fix. |

## Contributing, security and license

Contributions are welcome: read [CONTRIBUTING.md](CONTRIBUTING.md). Report security issues privately, as described
in [SECURITY.md](SECURITY.md). Released under the [MIT license](LICENSE) by [Entelech](https://entelech.ai).
