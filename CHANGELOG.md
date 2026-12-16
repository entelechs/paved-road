# Changelog

Every version of the paved road, newest first. An app repository made from the template gets this file too, so a
template update pull request shows here what changed and why. The course (`docs/course/`, in the template repository)
has a lesson per version.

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
