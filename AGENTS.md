# AGENTS.md

Instructions for AI coding agents (Claude Code, Codex, Copilot, Cursor, Gemini, ...) and for the people who work with
them. The AI review on every pull request checks changes against this file. Keep it short and true.

> **App teams:** replace the next section with your own app. Everything below it applies as it stands.

## This app

- **What it is:** _one sentence: what the app does and for whom._
- **Users and data:** _who signs in, and which personal or business data it touches._
- **Stack:** _language, framework, database; where the code lives (`src/`, `app/`, ...)._
- **Commands:** _install, test, run locally, e.g. `npm ci`, `npm test`, `npm run dev`._
- **Other systems:** _ERP, CRM, payments it talks to, and through which API._

## Rules for all code

**Security**
- Every page and API call checks, on the server, who the user is and what they may see. The UI alone is never enough.
- No passwords, keys or connection strings in code, config files or images. They come from environment variables
  that the hosting fills from its vault. Never read or print `.env` files.
- Never build SQL, URLs, HTML or shell commands by gluing user input into strings. Use parameters and encoders.
- Personal data: only what the app needs, never in logs, error messages or analytics.
- Other systems only through their agreed API, with the least rights that work.

**Changes**
- Small pull requests, one subject each. The description says what changes for the user, and which parts AI wrote.
- Every bug fix comes with a test that fails without the fix. Run the tests before you say something works.
- New packages only when needed. Check that the name is real and the package is maintained: the pipeline rejects
  packages that do not exist or are less than 14 days old.
- `GET /health` stays public, fast and free of secrets, and returns the version (`APP_VERSION`). Static websites
  have no `/health`: the pipeline writes `/version.json` instead.
- Database changes must work with the previous version of the code too: add first, remove later
  (`docs/runbooks/database-changes.md`). Dropping or renaming needs the `db-contract` label and a human.

## The pipeline: do not weaken it

This repository runs on the [paved road](docs/pipeline.md). Agents may read the pipeline, never weaken it.

- Do not edit `.github/`, `infra/`, `tools/ai-review/`, `Dockerfile`, `AGENTS.md`, `CLAUDE.md` or `.claude/` unless
  the person you work for asks for exactly that. Those paths need the reviewer's approval anyway (`.github/CODEOWNERS`).
- Never disable, skip or loosen a check to make a pull request pass. Fix the cause, or explain why it is a false
  positive and let a person decide.
- Never push to `main`, merge, release, roll back or touch cloud resources. People do that, through GitHub.
- Third-party actions are pinned to a full commit SHA. Values reach shell scripts through `env:`, never `${{ }}`.

## Where things are

| Path | What |
|---|---|
| `docs/pipeline.md` | how a change reaches production here: checks, preview, release, rollback |
| `docs/runbooks/` | incidents, alerts, backups and restores, database changes |
| `.github/workflows/` | the pipeline itself |
| `infra/` | one-time set-up and infrastructure files of the hosting |
| `templates/` | Dockerfiles, the `/health` contract, Claude Code settings for laptops |

Working on the paved road template itself? Read `CONTRIBUTING.md` in the template repository first.
