# 4. Releases, tags and rollback

**Tag:** v0.2.0 · **Files:** `.github/workflows/release.yml`, `rollback.yml`, `.github/rulesets/release-tags.json`

## A release is a button, not a merge

Merging to `main` puts nothing live. A release approver presses **Run workflow** on *Release* and writes in a few words
what goes live. The workflow checks again, starts the new version next to the live one, and only switches traffic when
the new one is healthy.

```mermaid
sequenceDiagram
  actor A as Release approver
  participant R as Release workflow
  participant Old as Live version (release-41)
  participant New as New version
  A->>R: Run workflow, reason: "dealer login"
  R->>R: approver? four eyes? checks green?
  R->>New: start beside the live one, no traffic
  R->>New: health and version check
  alt healthy
    R->>New: switch 100% of traffic
    R->>New: smoke test and security headers
    R->>R: tag release-42 (protected)
  else not healthy
    R->>New: discard; Old keeps all traffic
  end
  Note over Old: stays running for an instant rollback
```

**Four eyes:** the person who presses Release may not be the author of any change going out. One person cannot write
something and put it live alone.

## Release tags: the logbook

After every successful release the workflow creates an annotated tag `release-<run number>` on the exact commit that
went live. The tag message says who released, why, the image digest, which changes went out since the previous
release, and a link to the run. A ruleset forbids moving or deleting these tags.

```mermaid
gitGraph
  commit id: "feat: catalogue"
  commit id: "fix: prices" tag: "release-41"
  commit id: "feat: dealer login"
  commit id: "fix: login typo" tag: "release-42"
  commit id: "feat: favourites"
```

```bash
git tag -l 'release-*' --sort=-v:refname | head   # the latest releases
git show release-42                                 # who, why, image, changes, run link
git diff release-41 release-42 --stat               # exactly what changed between two releases
```

## Rollback versus revert

These solve different problems. Know which one you need.

| | Rollback | Revert |
|---|---|---|
| What | traffic back to the previous version, which is still running | a new commit that undoes a change in the code |
| How | *Rollback* workflow (button), empty input = the previous version | `git revert <commit>` on a branch, then a pull request |
| Speed | seconds | the normal route: checks, review, release |
| Code on `main` | unchanged: the broken change is still there | the change is gone |
| Use when | production is broken **now** | you decided the change should not exist |

The usual sequence in an incident: **rollback first** to stop the damage, **then revert** (or fix) through a normal
pull request, then release again.

```mermaid
flowchart LR
  X[release-42 is broken] --> RB[Rollback button<br/>release-41 live again<br/>in seconds]
  RB --> RV[git revert on a branch<br/>pull request, checks, review]
  RV --> REL[Release: release-43<br/>= release-41 code + other good changes]
```

## Exercises

1. Release twice in your practice repository. Run `git show` on both release tags and read the messages.
2. Try to delete one: `git push origin :refs/tags/release-1`. What stops you?
3. Press *Rollback*. Which version is live now? Is `main` changed?
4. Revert the last change through a pull request and release. Write down the three tags involved and what each means.
