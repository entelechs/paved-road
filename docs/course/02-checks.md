# 2. The checks on a pull request

**Tag:** v0.2.0 · **Files:** `.github/workflows/ci.yml`, `security.yml`, `ai-review.yml`

Every pull request runs the same checks. Each catches a different kind of mistake, and the ruleset blocks the merge
until the required ones are green.

```mermaid
flowchart LR
  PR([Pull request]) --> CI[Build · lint · tests]
  PR --> IMG[What goes live<br/>build and scan]
  PR --> SEC[Secrets<br/>gitleaks]
  PR --> DEP[Known vulnerabilities<br/>Trivy]
  PR --> SG[Code patterns<br/>Semgrep]
  PR --> WF[Workflow security<br/>actionlint · zizmor]
  PR --> AI[AI review<br/>advisory]
  CI & IMG & SEC & DEP & SG & WF --> G{All green?}
  G -->|yes| OK[Merge allowed<br/>after approval]
  G -->|no| FIX[Fix on the branch,<br/>push again]
```

| Check | Catches | When it is red |
|---|---|---|
| Build · lint · tests | code that does not build, style errors, broken behaviour | read the failing test; fix the code, or the test if the behaviour was meant to change |
| What goes live | containers: an image that does not start, runs as root, answers no `/health`, or has fixable HIGH/CRITICAL CVEs or secrets in a layer. Sites: a build that fails or puts a secret in the files | update the base image or package; never add `USER root`; keep keys out of the site build |
| gitleaks | a password, key or token anywhere in the history | rotate the secret first (it is leaked), then remove it; rewriting history is not enough |
| Trivy | dependencies with known vulnerabilities, Dockerfile mistakes | upgrade to the fixed version Trivy names |
| Semgrep | injection, unsafe deserialisation, weak crypto, and more (OWASP Top 10) | fix the pattern; only new findings fail a pull request |
| actionlint · zizmor · pin check | mistakes and injection risks in the workflows themselves, unpinned actions | follow the message; pin actions to a commit hash |
| AI review | logic and design problems, breaks of `AGENTS.md` | advisory: a human decides |

## Why so many, and why the AI review does not block

No single tool sees everything. A test does not see a leaked key; a secret scanner does not see broken logic. The AI
review is useful but can be wrong in both directions, so it comments and a person decides. Lesson 6 adds the checks
aimed at AI-written code.

## Exercises

1. On a practice branch, add a line that assigns a made-up password of 20 random letters and digits to a variable
   called `password`. Which check fails? Now remove it in a second commit. Does the check pass? Why not, and what must
   you do in real life? (This repository's own history once held such an example: see `.gitleaksignore` for how a
   known false positive is recorded, with a reason, instead of rewriting history.)
2. Lower the Node base image in the Dockerfile to an old version. What does the image check say?
3. Read the AI review comment on any pull request. Find one remark you disagree with, and say why in a reply.
