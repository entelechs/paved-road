# 6. AI guardrails

**Tag:** v0.3.0 · **Files:** `templates/claude/`, `.claude/settings.json`, `.github/guardrails/`, `security.yml`,
`.github/CODEOWNERS`, `.github/pull_request_template.md`

AI writes code fast and usually well, and it fails in its own typical ways. This step adds four guardrails aimed at
exactly those ways. None of them slows down normal work.

```mermaid
flowchart LR
  subgraph Laptop
    M[managed-settings.json<br/>set by IT, cannot be switched off]
    P[.claude/settings.json<br/>in the repository]
  end
  subgraph Pull request
    D[New packages<br/>exist and older than 14 days]
    O[Sensitive paths<br/>need the security reviewer]
    T[PR template<br/>which parts AI wrote]
  end
  M & P --> D & O & T --> Merge
```

## 1. The same rules on the laptop and in the repository

| Layer | Set by | Does |
|---|---|---|
| `managed-settings.json` | IT, via Intune | only the company's Claude account; no bypassing permissions; secrets unreadable; sandbox with network limited to GitHub and package registries; no unapproved plug-ins or MCP servers |
| `.claude/settings.json` | the repository | asks before `git push` and before fetching web pages; never reads `.env`; never edits the workflows (people do that, with the reviewer) |

The managed file wins over everything. The repository file travels with the code, so every developer on the project
gets it without doing anything.

## 2. Invented and brand-new packages

AI assistants sometimes name a package that does not exist. Attackers watch for those names and publish malware
under them ("slopsquatting"). Separately, most malicious uploads are caught within days, so a package published
yesterday is a higher risk than one with years of history.

```mermaid
flowchart TD
  A[Pull request adds a package] --> B{In DEPS_ALLOW?<br/>your own packages}
  B -->|yes| OK[Pass]
  B -->|no| C{Exists in npm, PyPI<br/>or NuGet?}
  C -->|no| F1[Fail: maybe invented.<br/>Check the spelling and the project page]
  C -->|yes| D{First release older<br/>than MIN_AGE_DAYS?}
  D -->|no| F2[Fail: brand new.<br/>Wait, or reviewer allows it]
  D -->|yes| OK
```

Only packages the pull request **adds** are checked, so an existing project passes on day one. Settings are repository
variables: `MIN_AGE_DAYS` (default 14) and `DEPS_ALLOW` (comma-separated names or prefixes like `@acme/*`).

Try it locally on any branch: `BASE_REF=main node .github/guardrails/deps.mjs`.

## 3. Sensitive code needs a second, named reviewer

`CODEOWNERS` now sends changes under folders like `auth/`, `login/`, `permissions/`, `payments/`, `billing/` and
`personal-data/` to `@SECURITY-REVIEWER`. Because the ruleset requires code-owner approval, those changes cannot merge
without that person, however many others approved. Add the app's own sensitive paths when you set it up.

## 4. Saying which parts AI wrote

The pull request template asks which tools helped and which parts they wrote, and asks the author to confirm they
understand every line. That tells the reviewer where to look hardest, and over time it shows where AI helps and where
it causes rework.

## Exercises

1. On a branch, add `"reqeusts-helper-utils": "1.0.0"` to `package.json`. What does the check say? Now add a package you
   know well. And one published this week (look on npmjs.com under *recently updated*).
2. Ask Claude Code in the repository to edit `.github/workflows/ci.yml`. What happens, and which file decides that?
3. Make a change in a folder called `auth/`. Who is asked to review?
4. Read `templates/claude/managed-settings.json` and find the rule that stops Claude Code from reading your SSH keys.
