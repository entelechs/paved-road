# 13. AI that explains and fixes

**Tag:** v0.11.0 · **Files:** `.github/ai-review/review.mjs`, `.github/workflows/ai-fix.yml`

Two questions come up on every pull request: *what does this change actually do?* and, when a check is red, *what went
wrong and how do we fix it?* The road now answers both, without giving the AI any power it should not have.

## The overview

The AI review already read the whole diff. It now also writes, at the top of its comment:

- **What changes**, in two or three sentences for the product owner, not the developer
- **Which parts** it touches, as a table
- **What could go wrong** in production: database changes, removed features, new outside services, pipeline changes
- **How to test it** on the preview

The person who approves the release reads this instead of the diff. It comes from the same models as the review, so
it works with any provider in `AI_REVIEW_MODELS`.

## The automatic fix

```mermaid
sequenceDiagram
  participant D as Developer
  participant C as CI
  participant F as ai-fix.yml
  participant A as Claude
  D->>C: push
  C-->>F: failed
  F->>F: same-repo PR? attempts left? branch not moved on?
  F->>A: failed logs + AGENTS.md
  A->>A: read logs and code, find the cause, edit (runs nothing)
  A-->>F: edited files + report
  F->>F: guard: no pipeline files changed?
  F->>D: one commit + comment: what went wrong, why, what changed, why it fixes it
  F->>C: the checks run again: the real test of the fix
  Note over D,C: a person still reviews and approves
```

The comment looks like this:

> 🛠️ **AI fix · CI · commit `3f2a1c9`** (attempt 1 of 2)
>
> **What went wrong:** the price test failed: totals were off by one cent.
> **Why:** `total()` added floats; 0.1 + 0.2 is not 0.3 in binary.
>
> | File | Change |
> |---|---|
> | `src/cart.ts` | sum in cents (integers), convert once at the end |
>
> **Why this fixes it:** the test compares cents; integer sums cannot drift.
> **For the reviewer:** check the rounding of discounts too.

## Why it is safe

The rules are enforced by the workflow, not by asking the model nicely:

| Risk | Guard |
|---|---|
| The pull request's code steals the job's secrets | nothing from the pull request runs in this job: Claude can only read and edit files, no commands. The tests run in the normal CI, without these secrets |
| A secret ends up in the fix | the workflow refuses a diff that contains the API key or a token of the job |
| The AI "fixes" a check by weakening it | it cannot change `.github/`, `infra/`, Dockerfiles, `AGENTS.md`, `CLAUDE.md`, `.claude/`: the workflow refuses the commit |
| An endless loop of fixes | at most `AI_FIX_MAX` attempts (default 2), counted from the commits' `AI-Fix-Attempt` trailer |
| Fixing old code | it only acts when the failed commit is still the head of the pull request |
| Outside code with secrets | never for forks or Dependabot |
| The AI pushes something unreviewed | it can only push to the pull request branch, and the checks, code owners and approvals apply as always |
| A bad fix goes live | merging is not releasing; a release needs an approver who is not the author |

## Turning it on

1. Secret `ANTHROPIC_API_KEY`; install the Claude GitHub App on the repository (its commits re-run the checks).
2. Repository variable `AI_FIX` = `true`.

## Who may change code

Reviewing and changing code are treated differently:

| | Who | Why |
|---|---|---|
| **Review and overview** | any model: Claude, GPT, Gemini, Kimi, DeepSeek, self-hosted, several side by side | it only reads and comments, labelled with the model's name; a person decides |
| **Changing code** | only official agent apps: Claude, Codex, Copilot, Gemini and Jules, Devin, Cursor, Amazon Q | every commit shows who really made it; a model without an official app never pushes under someone else's name |

Whatever agent made a change, the road treats it the same: checks, code owners, a person's approval (AI approvals do
not count), and the monthly report names the agent. The automatic fix stays out of pull requests an agent opened.

## Exercises

1. Break a test on purpose in a pull request and read the fix comment. Did it fix the code or the test? Which is right?
2. Why does the workflow, not Claude, run `git commit`? What would change if Claude could push?
3. Why may Claude not run the tests itself in this job, when that would make its fixes better?
4. A fix changes `package.json` to add a package. Which other check still has to pass?
