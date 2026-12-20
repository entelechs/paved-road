# Example: two apps in one repository

`api` and `web` share `packages/greeting`. `apps.yml` tells the pipeline about them:

- a pull request that changes `apps/web/` checks, builds and previews only `web`; a change in `packages/` does both;
- Release puts each app live on its own and tags it `release-api-<n>` or `release-web-<n>`; Rollback takes the app's name;
- `web` has a `migrate` command that runs once with its `tools` image before a release starts it.

The template's self-test reads this `apps.yml` in a Copier copy and checks which apps each kind of change selects.
Run the tests with `node --test apps/*/*.test.js`. See "Several apps in one repository" in `docs/pipeline.md`.
