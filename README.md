# Paved road

One reusable CI/CD template for every app we build or guide, at any client, on any hosting. Each app gets its own
copy in the client's GitHub organisation, owned by the client; pick a provider, run two set-up scripts. Every change then follows the same route:
**build → automatic checks → preview → approval → live → monitoring**, with rollback in seconds.

- **Any stack:** the app ships as a container. CI detects Node, .NET or Python; anything else sets `CI_COMMAND`.
- **Any provider:** the workflows call a small adapter. Included: Azure Container Apps, Google Cloud Run, and any
  Linux VM with Docker (Hetzner, DigitalOcean, an Azure/AWS VM, on-premises). Adding one = one script
  (`.github/deploy/README.md`).
- **No lock-in:** everything runs in the client's GitHub and cloud accounts. Nothing calls back to Entelech.

Open source under the MIT license: use it, change it, sell work built on it. Contributions are welcome
([CONTRIBUTING.md](CONTRIBUTING.md)); report security issues privately ([SECURITY.md](SECURITY.md)).

New to this? The course in [`docs/course/`](docs/course/README.md) explains every step, with diagrams and exercises;
each lesson matches a version tag of this template.

## What runs when

| When | Workflow | What |
|---|---|---|
| Every pull request | `ci.yml` | build, lint, tests; container image built, scanned (Trivy), started; `/health` must answer |
| | `security.yml` | gitleaks (whole history), Trivy on lock files and Dockerfile, Semgrep (OWASP Top 10), new packages must exist and be older than 14 days |
| | `ai-review.yml` | review by one or more models of any provider against `CLAUDE.md`, one combined comment |
| | `db-guard.yml` | migrations may only add; dropping or renaming needs the `db-contract` label (expand, then contract) |
| | `preview.yml` | its own preview behind sign-in, test data only, link posted on the PR, deleted when the PR closes |
| `@claude` in a comment | `claude.yml` | Claude Code fixes or explains on the PR branch; write access only; cannot merge or deploy |
| Merge to main | nothing goes live | PR rules from `infra/github-settings.sh`: approvals, code owners, checks green |
| Release (button) | `release.yml` | approvers only; checks again; new version starts beside the live one without traffic, is checked, then switched; automatic rollback if production then fails |
| Rollback (button) | `rollback.yml` | traffic back to the previous version, which is still running |
| Every 15 min | `monitor.yml` | `/health` on production; GitHub issue when it fails |
| Weekly | `zap.yml`, Dependabot | passive OWASP ZAP scan; dependency updates as normal PRs |
| Weekly | `infra-drift.yml` | Azure only: compares Azure with the `.bicep` files and opens an issue on any difference |
| Monthly | `report.yml` | evidence report as an issue: releases and approvers, rollbacks, reviews, check results, incidents |
| Quarterly | `restore-drill.yml` | opens an issue: restore the data to a copy and time it |

## Safety controls

Layered so that no single mistake, person, compromised dependency or pull request can put something unsafe live.

| Layer | Control |
|---|---|
| **Code** | gitleaks over the whole history; Semgrep (OWASP Top 10); Trivy on every lock file, the Dockerfile and IaC; AI review against `CLAUDE.md` |
| **Image** | scanned for fixable HIGH/CRITICAL CVEs *and* secrets in any layer; must not run as root; must start and answer `/health`; SBOM (CycloneDX) on every PR and every release (kept 400 days) |
| **Pipeline itself** | every third-party action pinned to a commit hash (a check fails on any tag); actionlint + zizmor on every PR (injection, permissions, credential leaks); no `${{ }}` inside shell scripts; checkouts without stored credentials; read-only token by default; workflows can never approve PRs |
| **Pull requests** | the PR's code never runs next to a credential: its image is built without any, and deploy scripts come from the base branch; no previews for forks or Dependabot |
| **Credentials** | OIDC to the cloud, no stored cloud passwords; separate identities for preview and production, each trusted only for its GitHub environment; outbound network traffic of credentialed jobs watched by harden-runner (`EGRESS_POLICY=block` + `EGRESS_ALLOWED` once known) |
| **Review** | code-owner approval for the pipeline, hosting and sensitive code; approvals dropped on new commits; last push approved by someone else; threads resolved; optional signed commits (`SIGNED_COMMITS=true`) |
| **Release** | approvers only; four eyes: the releaser wrote none of the changes going out (`FOUR_EYES=false` only for one-person teams); all checks again; the scanned image is deployed **by digest**; started beside the live version and checked before it gets traffic; production and security headers checked after (`REQUIRE_SECURITY_HEADERS=true` to block); automatic rollback; optional provenance attestation (`ATTESTATIONS=true`) |
| **Audit** | every release gets an immutable tag `release-<n>` (who, why, image digest, changes since, run link); tag ruleset forbids moving or deleting it |
| **After live** | health check every 15 minutes with an issue on failure; weekly passive ZAP scan; weekly CVE re-scan of dependencies; Dependabot for actions (hash pins), base images and packages |
| **AI-written code** | the same Claude Code rules on every laptop (`templates/claude/`, via Intune) and in the repository (`.claude/settings.json`); new packages must exist in their registry and be older than `MIN_AGE_DAYS` (invented names, fresh malicious uploads); sensitive paths need the security reviewer (`CODEOWNERS`); the PR template asks which parts AI wrote |
| **Previews** | behind sign-in, and a check fails the PR if a preview is reachable without it; test data only; deleted on close |

Running it: the set-up creates alerts (server errors, restarts), log retention and monthly budgets; the runbooks in
`docs/runbooks/` cover alerts, incidents (rollback first) and backups, and a workflow opens a restore drill every
quarter. Still a person's job before a serious launch: a third-party pentest, and turning on the database's own
backups.

## Who owns the code

The client does. Every app gets its own repository in the **client's** GitHub organisation, made as an independent
copy of this template: no fork link, no submodule, no action or script fetched from this repository at run time. The
MIT license (`LICENSE`) lets the client keep, change and hand over their copy without asking anyone, also after we
stop working together. We work in their repository as guests, with the rights they give us.

The template itself is public, so anyone (the client's IT, an auditor, another supplier) can read exactly what runs
in the pipeline before agreeing to it. The client's own copy is private by default: their code stays theirs.

Improvements to the template do not flow into client copies by themselves. Each copy records the template version it
follows (`.copier-answers.yml`, written by [Copier](https://copier.readthedocs.io)). When a newer version matters for a
client, `./infra/update-from-template.sh` in their repository opens a pull request with only the changes and the
`CHANGELOG.md` entries; they review and merge it like any other change, or leave it.

## Using it for a new app

1. New app: `NEW_REPO=<client-org>/<app> CLIENT_OWNER=<@team> REVIEWER=<@login> RELEASE_APPROVERS=<logins> ./infra/new-repo.sh`
   creates the client's own repository from the latest template version (needs Copier) and applies the PR rules
   (step 2). Existing app: copy everything
   except this README into its repository and run step 2. Either way, add a `Dockerfile` and `GET /health`
   (`templates/`), the app's own rules at the top of `CLAUDE.md`, and real logins in `.github/CODEOWNERS`.
2. `GH_REPO=<org>/<repo> REVIEWERS=1 RELEASE_APPROVERS=<logins> ./infra/github-settings.sh`: PR rules, the
   environments `preview` and `production`, security alerts. Run it again whenever the settings change.
3. Pick the provider and run its set-up (`infra/<target>/`; Azure also needs `ALERT_EMAIL`). It creates the resources in the client's account and
   prints (or with `SET_GH_VARS=1` sets) the variables per environment, including `DEPLOY_TARGET`.
4. Optional: `AI_REVIEW_MODELS` and its key for AI review (`.github/ai-review/README.md`).
5. First PR → preview link → merge → Release. Once real users are on it, set `PRODUCTION_URL` (monitoring and ZAP
   start) and add the provider's own uptime alert.

Choosing a provider: use the cloud the client already runs on (Microsoft 365 → Azure, Google Workspace → Cloud Run).
A VM only when the client wants its own servers or a fixed low price, and has someone to patch it.

## PR rules (`infra/github-settings.sh`)

| Rule | Setting |
|---|---|
| Human approvals | `REVIEWERS` (default 1); the author never counts; no bot or workflow can approve |
| Code owners | required; the pipeline, hosting and sensitive code need the reviewer named in `CODEOWNERS` |
| After new commits | approval dropped; the last push must be approved by someone else |
| Review threads | all resolved |
| Checks | build/tests, image scan, gitleaks, dependencies, new packages, database changes, Semgrep, workflow security, on an up-to-date branch |
| Merging | squash only, linear history, main cannot be force-pushed or deleted, branches deleted after merge |
| Production | environment `production` from main only; Release/Rollback only by `RELEASE_APPROVERS` |

Rulesets on private repositories need GitHub Team (or higher).

## Status

- Workflows, adapters and set-up scripts are syntax-checked; no expressions in shell scripts; all actions hash-pinned. The VM adapter ran a full cycle against stubs (stage,
  check, switch, cleanup, rollback, failed candidate, preview up/down).
- Since v0.3.0 also checked: the guard and report scripts have unit tests (`node --test`), the dependency guard ran
  against the real npm, PyPI and NuGet registries, the database guard and the report ran against real git and GitHub
  data, a Copier copy and update were tested end to end, and both `.bicep` files build and pass the Bicep linter.
- **Not yet run on a real cloud.** Before the first client: one test repository per provider through the checklist in
  `.github/deploy/README.md`. The Azure and Cloud Run IAP steps are the most likely to need a fix, and the first run
  of zizmor/actionlint on GitHub may flag details the local checks could not (those tools could not run here). The
  Bicep deployment, the what-if filter and the alerts have not met a real subscription yet.
