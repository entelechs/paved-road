# Contributing

Improvements are welcome: a new provider adapter, a sharper check, a clearer lesson, a bug fix.

## How

1. Open an issue first for anything bigger than a small fix, so we can agree on the approach.
2. Work on a branch and open a pull request. The template's own checks run on it.
3. Keep it small, one subject per pull request, with commit messages like `feat(adapter): ...` or `fix(ci): ...`.
4. Say in the description what changes for teams using the template, and update `CHANGELOG.md`.
5. If a change touches what a lesson teaches, update the lesson in `docs/course/` too.

## Rules of thumb

- Everything runs in the user's own accounts. Nothing may call back to us or to a service they did not choose.
- Actions are pinned to a full commit SHA, with the version in a comment.
- No expressions (`${{ }}`) inside shell scripts: pass values through `env:`.
- A new check must be cheap on a normal pull request and explain in its failure message what to do.

## Support

This template is maintained by [Entelech](https://entelech.ai) for the apps we build and guide. We read every issue and
pull request, but we cannot promise support or response times for setups we are not involved in.
By contributing you agree that your contribution is licensed under the MIT license of this repository.
