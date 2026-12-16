# How a change reaches production

This repository runs on the **paved road**: one route from a code change to production, the same for every change and
every person. Nothing goes live without passing it, and anything that goes live can be undone in seconds.

```mermaid
flowchart LR
  B[Branch] --> PR[Pull request]
  PR --> C{Checks}
  C -->|all green| PV[Preview<br/>behind sign-in]
  PV --> R{Review}
  R -->|approved| M[Merge to main]
  M --> REL[Release button<br/>approvers only]
  REL --> BG[New version starts<br/>beside the live one]
  BG -->|healthy| LIVE[Live]
  BG -->|unhealthy| KEEP[Old version stays live]
  LIVE -.->|Rollback button| PREV[Previous version<br/>in seconds]
```

## Your daily work

1. **Branch** from `main`: `git switch -c feat/price-list`.
2. **Open a pull request.** Fill in the template, including which parts AI wrote.
3. **Wait for the checks** (a few minutes). A red check says what is wrong and what to do. With `AI_FIX` on, Claude
   tries to fix it first and explains in a comment what went wrong and what it changed (see below).
4. **Open the preview.** The pull request gets a comment with its own link, behind your company sign-in, on test data.
5. **Get a review.** At least one colleague approves; changes to the pipeline or to sensitive code (login, payments,
   personal data) also need the named reviewer. New commits reset the approval.
6. **Merge.** Squash merge: one commit per change on `main`. Merging does **not** put anything live.

Ask `@claude` in a pull request comment for a fix or an explanation, or another model if your team set it up:
`@kimi`, `@deepseek`, `@glm`, `@qwen`, `@minimax`, `@openrouter`. It pushes to your branch, and the same checks apply.

## What the AI does on your pull request

| When | What you get |
|---|---|
| The pull request opens or changes | **An overview** at the top of the AI review comment: what changes for users, which parts, what could go wrong, how to test it on the preview. Then the findings, inline. |
| A check fails | **A fix** (with `AI_FIX=true`): Claude reads the failed logs and the code, and pushes one commit that fixes the cause, with a comment: what went wrong, why, the changes per file, why it fixes it, and the exact diff. It runs nothing itself; the checks run again on the commit. |
| It cannot fix it safely | A comment that says why, and what a person should look at. Nothing is pushed. |
| Two attempts did not help | It stops and asks a person (`AI_FIX_MAX`). |

The AI never touches the pipeline (`.github/`, `infra/`, Dockerfiles, `AGENTS.md`, `CLAUDE.md`), never skips or
loosens a check, and cannot merge or release. Everything it pushes needs the same review and approval as your own code.

## The checks on every pull request

| Check | Fails when |
|---|---|
| Build · lint · tests | the app does not build, a linter or type check complains, or a test fails |
| What goes live | containers: the image has a fixable high or critical vulnerability, contains a secret, runs as root, or does not answer `/health`. Sites: the build fails, or a secret ends up in the files |
| No secrets in the code | a password, key or token is anywhere in the history |
| Known vulnerabilities | a dependency has a known high or critical vulnerability |
| New dependencies | an added package does not exist or is less than 14 days old |
| Database changes | a migration drops, renames or narrows something without the `db-contract` label |
| Code patterns | Semgrep finds a known insecure pattern (OWASP Top 10) |
| Workflow security | a change to the pipeline is unsafe or uses an unpinned action |
| AI review | advisory: one comment with findings; a person decides |

On a platform (Vercel, Cloudflare Pages, Render, Fly.io) the route is the same; the platform does the hosting. The
preview is the platform's, the release is a platform deployment checked by the pipeline, and rollback uses the
platform's own history. Static sites are checked on `/version.json` instead of `/health`.

## Releasing and rolling back

| You want to | Do | What happens |
|---|---|---|
| put `main` live | Actions → **Release** → Run, with a reason | checks run again; the new version starts next to the live one without traffic, is checked, then gets all traffic; it rolls back by itself if production then fails; a `release-<n>` tag records who, why and what |
| undo a release | Actions → **Rollback** → Run (empty = previous) | traffic goes back to the previous version, which never stopped; seconds, no rebuild |
| undo a change for good | `git revert <commit>` in a pull request, then Release | the normal route, with checks and review |

Only the people in `RELEASE_APPROVERS` can release or roll back, and nobody can release changes they wrote
themselves (four eyes).

## When something is wrong

| Situation | Start here |
|---|---|
| production is down or wrong | [incident procedure](runbooks/incident.md): rollback first, investigate later |
| an alert mail or issue arrived | [what each alert means](runbooks/alerts.md) |
| data must come back | [backups and restore](runbooks/backup-restore.md) |
| you need to rename or remove something in the database | [expand, then contract](runbooks/database-changes.md) |

## Scheduled jobs

| When | What |
|---|---|
| every 15 minutes | health check of production; an issue if it fails |
| weekly | passive security scan of production, dependency updates as pull requests, infrastructure drift check (Azure) |
| monthly | evidence report as an issue: releases, approvals, checks, incidents |
| quarterly | restore drill issue: prove the backups work |

## Settings

Repository and environment variables (Settings → Secrets and variables → Actions) control the pipeline. The ones you
are most likely to change:

| Variable | Default | Meaning |
|---|---|---|
| `RELEASE_APPROVERS` | none | GitHub logins that may release and roll back |
| `APP_DIR` | `.` | folder of the app inside the repository |
| `CI_COMMAND` | detected | your own test command instead of the detected one |
| `MIN_AGE_DAYS` | `14` | minimum age of a new package |
| `DEPS_ALLOW` | none | your own packages that skip the age check, e.g. `@acme/*` |
| `PRODUCTION_URL` | none | set once live: starts monitoring and the weekly scan |
| `AI_REVIEW_MODELS` | none | models for the AI review and the change overview, one per line: Claude, GPT, Gemini, Kimi, DeepSeek, GLM, Qwen, Grok, self-hosted (`.github/ai-review/README.md`) |
| `AI_FIX` | off | `true`: failing checks on pull requests are fixed automatically (needs the Claude GitHub App and a model key) |
| `AI_FIX_MAX` | `2` | automatic fix attempts per pull request before it asks a person |
| `AI_AGENT_MODELS` | none | which model answers `@kimi`, `@deepseek`, ... in comments, one per line: `kimi=<model id>` |
| `AI_FIX_PROVIDER`, `AI_FIX_MODEL` | Claude | another model for the fix: `kimi`, `deepseek`, `glm`, `qwen`, `minimax`, `openrouter` or `custom`, with secret `AI_FIX_API_KEY` |
| `PREVIEWS` | pipeline | `platform`: the platform's own Git integration makes previews; `off`: no previews |
| `DEPLOY_KIND` | the adapter's default | e.g. `source` on Vercel for a full Next.js app that Vercel builds |

## Updates to the road itself

The pipeline comes from the open-source [paved road](https://github.com/entelechs/paved-road) template, and this copy
is yours. `.copier-answers.yml` records which template version it follows. To bring in a newer version:
`./infra/update-from-template.sh` opens a pull request with only the changes and their changelog. Review it like any
other change, or leave it.
