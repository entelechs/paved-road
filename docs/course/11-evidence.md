# 11. Evidence for management

**Tag:** v0.8.0 · **Files:** `.github/report/report.mjs`, `.github/workflows/report.yml`

## The question every manager and auditor asks

"How do we know the rules are actually followed?" Everything the road does already leaves a trace in GitHub:
protected release tags, pull request reviews, workflow runs, issues. This step collects those traces into one report
every month, without anyone filling anything in, so it cannot be tidied up afterwards.

```mermaid
flowchart LR
  T[release-N tags<br/>who, why, which image] --> R
  P[Pull requests<br/>and reviews] --> R
  W[Workflow runs<br/>checks, scans, rollbacks] --> R
  I[Issues<br/>incidents, drift, drills] --> R
  R[report.yml<br/>1st of the month] --> IS[Issue: Evidence report 2026-11]
  R --> A[File kept 400 days]
```

## What the report shows

| Section | Answers | From |
|---|---|---|
| In short | how much went live, how often it went wrong | everything below |
| Releases | what went live, when, released by whom (the approver), why | `release-N` tag messages |
| Rollbacks | when the safe button was used, by whom | runs of `rollback.yml` |
| Changes merged | did someone other than the author approve each change? | pull requests and reviews |
| Checks and scans | how often the checks passed | runs of `ci.yml` and `security.yml` |
| Incidents, drift, drills | what went wrong, what changed by hand, whether backups were proven | labelled issues |

The line to watch is **Four eyes = no**: a change that reached `main` without someone else's approval. The rules make
that impossible, so it means an administrator bypassed them. That is sometimes right in an emergency, and should
always have a reason.

## Using it

- Read it in the monthly meeting: five minutes, the *In short* block first.
- An auditor asks "show me who approved release 14": the tag message and the run link answer it.
- Any month on demand: run *Monthly report* by hand with `month: 2026-10`.

## How the parts fit together

```mermaid
gitGraph
  commit id: "v0.1.0 base" tag: "v0.1.0"
  commit id: "course" tag: "v0.2.0"
  commit id: "AI guardrails" tag: "v0.3.0"
  commit id: "Copier" tag: "v0.4.0"
  commit id: "production" tag: "v0.5.0"
  commit id: "database" tag: "v0.6.0"
  commit id: "Bicep" tag: "v0.7.0"
  commit id: "report" tag: "v0.8.0"
```

Each lesson is one version of the template. To see the road as it was at any lesson, `git switch --detach v0.5.0`;
to see what one lesson added, `git diff v0.4.0 v0.5.0`.

## Exercises

1. Run *Monthly report* by hand for this month. Which numbers surprise you?
2. Find the release tag for the last release (`git show release-<n>`). Match it to its line in the report.
3. Ask an administrator to merge a pull request without approval in a practice repository (bypass). What does the
   report show next month?
