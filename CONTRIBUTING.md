# Contributing

Improvements are welcome: a new provider adapter, a sharper check, a clearer lesson, a bug fix. This page is also the
brief for AI agents working on the template itself; `AGENTS.md` is written for the apps built on it.

## How

1. For anything bigger than a small fix, open an issue first, so we can agree on the approach.
2. Work on a branch and open a pull request. The template's own checks run on it, including the example app.
3. Keep it small, one subject per pull request, with lowercase conventional commits: `feat(adapter): ...`,
   `fix(ci): ...`, `docs(course): ...`.
4. Say in the description what changes for teams using the template, and add a `CHANGELOG.md` entry.
5. If a change touches what a lesson teaches, update the lesson in `docs/course/` too.

## Check your change locally

```bash
node --test .github/guardrails/*.test.mjs .github/report/*.test.mjs .github/deploy/*.test.mjs examples/hello-node/*.test.js examples/two-apps/apps/*/*.test.js
(cd .github/ai-review && npm ci && node --test)
git ls-files '*.sh' | xargs -n1 bash -n
az bicep build --file infra/azure-container-apps/prod.bicep --stdout > /dev/null
uvx copier copy --defaults --vcs-ref HEAD --data app_name=try . /tmp/try   # what a client copy gets
```

On a pull request, *Template self-test* runs the same, and the normal CI builds, scans and starts
`examples/hello-node` (the template repository sets the variable `APP_DIR=examples/hello-node`).

## Two audiences, two kinds of files

| Only in the template repository (`_exclude` in `copier.yml`) | Also in every client copy |
|---|---|
| `README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `docs/course/`, `examples/`, `copier.yml`, `infra/new-repo.sh`, `.github/workflows/template-*.yml` | everything else: the workflows, `AGENTS.md`, `CLAUDE.md`, `docs/pipeline.md`, `docs/runbooks/`, `infra/`, `templates/` |

Write files in the right column for their reader: the template README for people deciding whether to use the road;
`docs/pipeline.md` and the runbooks for a team that already does.

## Rules of thumb

- Everything runs in the user's own accounts. Nothing may call back to us or to a service they did not choose.
- Actions are pinned to a full commit SHA, with the version in a comment.
- No expressions (`${{ }}`) inside shell scripts: pass values through `env:`.
- A new check must be cheap on a normal pull request, and its failure message says what to do.
- A version tag (`vX.Y.Z`) is never moved once pushed. A fix gets a new patch version.

## Releasing a template version

1. Merge the pull request with a **merge commit**, so its version tags stay in `main`'s history.
2. Tag the merge, or the last commit of the change: `git tag -a v0.9.0 -m "v0.9.0: <what>"` and push the tag.
3. Copies pick it up with `./infra/update-from-template.sh`.

## Support

This template is maintained by [Entelech](https://entelech.ai) for the apps we build and guide. We read every issue and
pull request, but we cannot promise support or response times for setups we are not involved in.
By contributing you agree that your contribution is licensed under the MIT license of this repository.
