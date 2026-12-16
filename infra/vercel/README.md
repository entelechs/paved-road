# Vercel set-up (`DEPLOY_TARGET=vercel`)

Two modes:

| Mode | For | Who builds |
|---|---|---|
| `site` (default) | static websites: marketing, documentation, landing pages, a static export | the pipeline, without credentials; Vercel serves exactly the checked files |
| `source` (`DEPLOY_KIND=source`) | full apps: Next.js with API routes, server actions, middleware | Vercel, from the committed files of the approved commit, with the project's own environment variables |

In both modes nothing reaches the domain without the release approval, and every release is checked on its own address
before it is promoted. In `source` mode the app returns `APP_VERSION` on `GET /health` (Vercel passes it in), e.g. a
Next.js route `app/health/route.ts` that returns `{ ok: true, version: process.env.APP_VERSION }`.

## Once, in Vercel (about 10 minutes)

1. **Project:** Add New → Project, in the client's own team. Framework preset *Other*. Do **not** import the Git
   repository, or disconnect it afterwards (Settings → Git → Disconnect). The pipeline deploys, not Vercel's Git
   integration: otherwise every merge would go live without the release approval.
2. **Preview protection:** Settings → Deployment Protection → *Vercel Authentication*, Standard Protection. Previews
   and staged releases then need a Vercel sign-in; the production domain stays public.
3. **Pipeline access to protected deployments:** same page → *Protection Bypass for Automation* → create a secret.
4. **Token:** Account Settings → Tokens → create one scoped to the client's team only, with an expiry. Put a renewal
   in the calendar.
5. **Domain:** Settings → Domains → the production domain.
6. **IDs:** Settings → General → *Project ID*; Team Settings → General → *Team ID*.

## Once, in GitHub

| Where | Name | Value |
|---|---|---|
| Repository variable | `DEPLOY_TARGET` | `vercel` |
| Repository variables | `VERCEL_ORG_ID`, `VERCEL_PROJECT_ID` | the Team ID and Project ID |
| Repository variable (optional) | `SITE_DIR`, `SITE_BUILD_COMMAND` | if the build output is not `dist`, `build`, `out`, `public` or `site` |
| Secret in environments `preview` and `production` | `DEPLOY_TOKEN` | the Vercel token |
| Secret in environments `preview` and `production` | `PROTECTION_BYPASS_SECRET` | the bypass secret from step 3 |
| Repository variable, once live | `PRODUCTION_URL` | `https://www.client.example` |

Then open a pull request: the preview link appears on it, behind Vercel sign-in.

## Previews: Vercel's or the pipeline's

| `PREVIEWS` | Who makes the previews | Notes |
|---|---|---|
| unset | the pipeline, one per push | keep Vercel's Git integration disconnected |
| `platform` | Vercel's Git integration | simpler, and works for every framework. Connect the repository, but keep production for the pipeline with `vercel.json`: `{ "git": { "deploymentEnabled": { "main": false } } }`. Vercel then builds pull requests with the project's preview variables, so put no production secrets there. Not for repositories that accept outside contributions. |

## How it maps to the road

| Road step | On Vercel |
|---|---|
| Preview per pull request | a preview deployment per push, tagged with the PR number, removed when the PR closes |
| Release: start without traffic | a production deployment with `--skip-domain`: built, reachable on its own address, not yet on the domain |
| Release: check, then switch | the pipeline reads `version.json` on it, then `vercel promote`: instant, the same files |
| Rollback | `vercel rollback` to the previous production deployment |

Security headers for the site go in `vercel.json` (`headers`); the release step warns when they are missing.
