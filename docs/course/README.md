# The paved road, as a course

This course teaches the route every change takes from a laptop to production, and why each step is there. It is
written for developers and IT people at the client who will own the pipeline, and for anyone at Entelech who sets it
up. No prior DevOps knowledge needed; you should know what Git and a pull request are.

## How the course is built: one tag per change

The template's history *is* the course. Every improvement was made as one commit, tagged with a version, and has a
lesson that explains it. You can step through the template as it grew, compare two steps, or go back to any step.

```mermaid
gitGraph
  commit id: "pipeline, previews, releases" tag: "v0.1.0"
  commit id: "course: foundations" tag: "v0.2.0"
  commit id: "AI guardrails" tag: "v0.3.0"
  commit id: "template updates (Copier)" tag: "v0.4.0"
  commit id: "alerts, budget, runbooks" tag: "v0.5.0"
  commit id: "database change guard" tag: "v0.6.0"
  commit id: "infrastructure as code" tag: "v0.7.0"
  commit id: "monthly report" tag: "v0.8.0"
  commit id: "clarity, AGENTS.md, examples" tag: "v0.9.0"
  commit id: "websites on Vercel and Cloudflare Pages" tag: "v0.10.0"
  commit id: "apps on platforms, AI overview and fixes" tag: "v0.11.0"
```

| Lesson | Tag | What you learn |
|---|---|---|
| [1. Branches and pull requests](01-branches.md) | v0.2.0 | why `main` is always releasable, how a change travels, squash merges |
| [2. The checks on a pull request](02-checks.md) | v0.2.0 | what each check catches and what to do when it is red |
| [3. Previews](03-previews.md) | v0.2.0 | a private test address per change, and why its scripts come from `main` |
| [4. Releases, tags and rollback](04-releases-and-rollback.md) | v0.2.0 | blue/green releases, release tags, rollback versus revert |
| [5. Security layers](05-security.md) | v0.2.0 | why no single mistake can put something unsafe live |
| [6. AI guardrails](06-ai-guardrails.md) | v0.3.0 | the same rules on the laptop and in the pipeline, invented packages, sensitive code |
| [7. Template updates without lock-in](07-template-updates.md) | v0.4.0 | how a client copy gets improvements as a pull request |
| [8. Running in production](08-production.md) | v0.5.0 | alerts, logs, budget, backups and incidents |
| [9. Database changes](09-database-changes.md) | v0.6.0 | expand and contract, so a rollback never breaks the data |
| [10. Infrastructure as code](10-infrastructure-as-code.md) | v0.7.0 | the cloud set-up as reviewed files, and drift |
| [11. Evidence for management](11-evidence.md) | v0.8.0 | the monthly report from release tags and checks |
| [12. Websites and apps on a platform](12-websites.md) | v0.10.0, v0.11.0 | Vercel, Cloudflare Pages, Render, Fly.io: what the platform does, what the road still adds |
| [13. AI that explains and fixes](13-ai-fix.md) | v0.11.0 | the change overview, automatic fixes for failing checks, and their guardrails |
| [14. Several apps in one repository](14-several-apps.md) | v0.16.0 | `apps.yml`: checks, previews, releases and rollback per app in a monorepo |
| [15. A server with no open ports](15-vm-docker-tunnel.md) | v0.17.0 | Cloudflare Tunnel and Access, blue/green with Caddy, a database per preview, a real restore drill |

## Working with the tags

```bash
git tag -l 'v*' -n1                 # every step, with its one-line description
git switch --detach v0.3.0          # look at the template exactly as it was after step 3
git switch main                     # back to the latest
git diff v0.2.0 v0.3.0 --stat       # which files one step changed
git diff v0.2.0 v0.3.0              # what it changed, line by line
git revert <commit of a step>       # undo one step on a branch, as a normal pull request
```

Template versions (`v1.2.3`) are different from release tags (`release-42`), which you meet in lesson 4:

| Tag | Where | Means | Made by |
|---|---|---|---|
| `v0.3.0` | the template repository | a version of the road itself; client copies update between these | a person, when a step is done |
| `release-42` | each app repository | this exact commit went to production, by whom and why | the Release workflow, never by hand |

## Exercises

Every lesson ends with a few exercises. Do them in a throwaway repository made from the template
(`NEW_REPO=<your-account>/paved-road-practice ./infra/new-repo.sh`), never in a client's app.
