# 1. Branches and pull requests

**Tag:** v0.2.0 · **Files:** `infra/github-settings.sh`, `.github/rulesets/main.json`, `.github/CODEOWNERS`

## The one rule

`main` is always in a state that could go live. Nobody pushes to it directly; every change arrives through a pull
request that passed the checks and was approved by someone other than its author. Because of that, a release is never
a scramble: you release whatever `main` is.

## How a change travels

```mermaid
gitGraph
  commit id: "release-41" tag: "release-41"
  branch feat/dealer-login
  checkout feat/dealer-login
  commit id: "add login page"
  commit id: "fix: review comment"
  checkout main
  branch fix/price-rounding
  checkout fix/price-rounding
  commit id: "round prices per line"
  checkout main
  merge fix/price-rounding id: "fix(prices): round per line (#12)"
  merge feat/dealer-login id: "feat(auth): dealer login (#11)"
  commit id: "release-42" tag: "release-42"
```

1. **Branch** from `main`: `git switch -c feat/dealer-login`. One subject per branch; small is better.
2. **Commit** as often as you like. Commit messages follow `type(scope): what` (`feat`, `fix`, `docs`, `chore`),
   lower case.
3. **Open a pull request.** The checks start (lesson 2) and a preview appears (lesson 3).
4. **Review.** A code owner approves. New commits after an approval drop it, and the last push must be approved by
   someone else than the one who pushed it.
5. **Squash merge.** The whole branch becomes one commit on `main`, titled after the pull request. The branch is
   deleted.
6. **Release** later, with a button (lesson 4). Merging never puts anything live.

## Why squash and a straight line

```mermaid
flowchart LR
  A["Branch with 7 commits<br/>wip, typo, fix test, ..."] -->|squash merge| B["One commit on main<br/>feat(auth): dealer login (#11)"]
  B --> C["Easy to read<br/>Easy to revert<br/>Each commit was reviewed"]
```

- Every commit on `main` is a reviewed, tested whole. Reverting a change is reverting one commit.
- The history reads like a changelog, which the monthly report (lesson 11) uses.
- No merge commits, no force pushes, `main` cannot be deleted: the ruleset enforces all three.

## Who must approve what

`.github/CODEOWNERS` maps paths to people. The ruleset requires a code owner's approval, so a change to the pipeline,
the hosting or sensitive code (login, payments, personal data) needs the named reviewer, whoever else approved.

```mermaid
flowchart TD
  PR[Pull request changes files] --> Q{Which paths?}
  Q -->|src/catalog/...| T[Anyone from the team]
  Q -->|.github/, infra/, Dockerfile| R[The reviewer]
  Q -->|src/auth/, payments, personal data| S[The security reviewer]
  T & R & S --> M[Merge allowed when every matching owner approved and checks are green]
```

## Exercises

1. In your practice repository, try `git push origin main` with a change. What stops you, and where is that rule set?
2. Open a pull request, approve it with a second account, then push one more commit. What happened to the approval?
3. Merge it and look at `git log --oneline main`. How many commits did your branch become?
