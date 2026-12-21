# 14. Several apps in one repository

**Tag:** v0.16.0 · **Files:** `apps.yml`, `.github/deploy/apps.mjs`, `.github/workflows/ci.yml`, `preview.yml`,
`release.yml`, `rollback.yml`, `examples/two-apps/`

## Why one repository for several apps

Two dashboards for the same company often share more than they differ: the same sign-in, the same UI package, the
same lock file. Keeping them in one repository (a monorepo) means one pull request can change the shared button and
both apps at once, reviewed together.

The road used to assume one app per repository. With two apps that goes wrong in two ways: every change rebuilds and
releases both, and a release of one puts the other live too, ready or not.

## How the road sees the apps

A file `apps.yml` in the root lists them. Every workflow starts with a small job, *Which apps*, that reads it and
the list of changed files, and hands the apps to the next jobs as a matrix: the same jobs, once per app.

```mermaid
flowchart LR
  PR[Pull request changes<br/>apps/fleet/ and packages/ui/] --> W{Which apps}
  W -->|apps/fleet/ is fleet's folder| F[fleet: checks, image, preview]
  W -->|packages/** is shared| S[shop: checks, image, preview]
  F --> ALL[CI · all apps]
  S --> ALL
```

A change in `apps/fleet/` only touches `fleet`. A change in a `shared` path (`packages/**`, the lock file) touches
both. A change to `apps.yml` or `.github/` touches everything, because the way apps are built changed.

## Releasing one app

Release asks which apps go live. Empty means: those changed since their own last release. Each app goes through the
same route as before (checks, scan, stage without traffic, check, switch, check production, automatic rollback) in
its own job, one after the other, and gets its own tag:

| Tag | Means |
|---|---|
| `release-42` | one app: run 42 went live |
| `release-shop-42` | several apps: `shop` went live in run 42 |
| `release-fleet-42` | `fleet` went live in the same run |

If `fleet` fails its health check, it rolls back by itself and gets no tag, while `shop` stays live. Rollback asks
for the app's name and only moves that app's traffic. Four eyes still holds: the releaser wrote none of the changes
since each app's own last tag.

## Settings per app

Most settings are the same for every app: who may release, the hosting, the secrets. Some differ, such as the
address. A variable with the app's name in front wins for that app: `SHOP_PRODUCTION_HOST` for `shop`,
`PRODUCTION_HOST` for the others. Secrets stay per GitHub environment, shared by the apps.

## The required check

Branch rules require checks by name. With apps that only run when they changed, a per-app name would block every
pull request that does not touch that app. So there is one more job, `CI · all apps`, green when every app that ran
is green. `infra/github-settings.sh` requires that one when it finds `apps.yml`.

## Safe on pull requests

A pull request can change `apps.yml`, so it decides what is built. It cannot decide how it is deployed: the preview
reads the pull request's `apps.yml` with the base branch's script, and the deploy scripts (also from the base
branch) check every entry again: names of lowercase letters and dashes, numeric ports, plain paths. Hosting addresses
and credentials come from variables and secrets, never from the file.

## Exercises

1. Copy `examples/two-apps` into a practice repository. Open a pull request that changes only `apps/web/server.js`.
   Which checks and previews appear? Change `packages/greeting/index.js` in the same pull request: what changes?
2. Release with an empty **apps** input, then again straight away. Why does the second run stop?
3. Set `WEB_PRODUCTION_URL` and `PRODUCTION_URL` to different addresses. Which app uses which, and why?
4. Make `web`'s `/api/health` fail on purpose in a release of both apps. What happens to `api`, and which tags exist
   afterwards?
