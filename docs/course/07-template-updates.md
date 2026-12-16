# 7. Template updates without lock-in

**Tag:** v0.4.0 · **Files:** `copier.yml`, `infra/new-repo.sh`, `infra/update-from-template.sh`, `CHANGELOG.md`

## The problem

"The client owns their copy" has a weak spot: copies fall behind. A fix to the template (a new check, a patched
action) does not reach an app made from it last year. Forcing updates in from outside would bring the lock-in back.

## The solution: versions, and an update as a pull request

[Copier](https://copier.readthedocs.io) makes the copy and writes down which template version it came from
(`.copier-answers.yml`). Later, Copier can work out what changed in the template between that version and a newer one,
and apply only that to the app, leaving the app's own changes alone.

```mermaid
flowchart LR
  subgraph Template [entelechs/paved-road]
    V3[v0.3.0] --> V4[v0.4.0] --> V5[v0.5.0]
  end
  subgraph Client [client-org/configurator]
    C1[copy at v0.4.0<br/>+ the app's own code]
    PR[Pull request:<br/>update v0.4.0 → v0.5.0]
    C2[main, now on v0.5.0]
  end
  V4 -. new-repo.sh .-> C1
  V5 -. update-from-template.sh .-> PR
  C1 --> PR -->|checks, code owners,<br/>client merges| C2
```

```mermaid
gitGraph
  commit id: "chore: start from v0.4.0"
  commit id: "feat: configurator"
  commit id: "feat: dealer login"
  branch chore/paved-road-update
  checkout chore/paved-road-update
  commit id: "update v0.4.0 → v0.5.0"
  checkout main
  merge chore/paved-road-update id: "chore: update the paved road (#21)"
  commit id: "release-9" tag: "release-9"
```

## What the client controls

- The update is a pull request in **their** repository: the same checks, the same code owners, their decision.
- They can skip a version, wait, or never update. Nothing breaks if they do.
- `CHANGELOG.md` comes along in the pull request, so the reviewer reads what changed and why.
- If the app changed a file the template also changed, the pull request shows conflict markers in that file. Resolve
  them on the branch; the checks fail while markers are left.

## Template versions

Versions are git tags on the template (`v0.5.0`). Copier uses the newest by default. Rule of thumb:

| Change | Version step | Example |
|---|---|---|
| a fix that changes nothing for the app | patch, `v0.5.1` | a pinned action updated |
| something new, nothing to do for the app | minor, `v0.6.0` | a new optional check |
| the app must act (a new variable, a renamed file) | major, `v1.0.0` | explain the steps in `CHANGELOG.md` |

## Exercises

1. Make a practice copy at an older version: `TEMPLATE_REF=v0.4.0 NEW_REPO=<you>/practice ./infra/new-repo.sh`. Open
   `.copier-answers.yml`.
2. In the copy, change a line in `CLAUDE.md`. Then run `./infra/update-from-template.sh`. What does the pull request
   contain, and did your line survive?
3. Read `copier.yml`. Which files never reach a client copy, and why?
