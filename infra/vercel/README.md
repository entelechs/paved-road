# Vercel set-up (`DEPLOY_TARGET=vercel`)

For static websites: marketing sites, documentation, landing pages, a Next.js static export. The pipeline builds the
site, checks it, and hands Vercel exactly those files. Vercel serves them and keeps every deployment for rollback.
For an app with a server or a database, use a container target instead (see the main README).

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

## How it maps to the road

| Road step | On Vercel |
|---|---|
| Preview per pull request | a preview deployment per push, tagged with the PR number, removed when the PR closes |
| Release: start without traffic | a production deployment with `--skip-domain`: built, reachable on its own address, not yet on the domain |
| Release: check, then switch | the pipeline reads `version.json` on it, then `vercel promote`: instant, the same files |
| Rollback | `vercel rollback` to the previous production deployment |

Security headers for the site go in `vercel.json` (`headers`); the release step warns when they are missing.
