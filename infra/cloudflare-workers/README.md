# Cloudflare Workers set-up (`DEPLOY_TARGET=cloudflare-workers`)

For a website with a small server part in the same Worker: a contact form, redirects, security headers, a few API
routes, using Cloudflare's KV, email or other bindings. The pipeline builds the static files and bundles the Worker in
a job without credentials; the deploy job only uploads that bundle as a new **version**. For only static files, use
`cloudflare-pages`; for an app with a database server, a container target.

## Once, in Cloudflare (about 10 minutes)

1. **Worker:** the Worker may already exist (deployed by hand with `wrangler deploy`): the pipeline takes it over as
   it is, with its domains, bindings and secrets. A new one: deploy it once by hand, so its domain and secrets exist.
2. **Preview URLs:** the Worker → Settings → Domains & Routes → *Preview URLs* on. The bundle sets `preview_urls`
   unless your config turns it off. Previews live at `<alias>-<worker>.<subdomain>.workers.dev`.
3. **Preview protection:** Zero Trust → Access → Applications → add a self-hosted application for
   `*-<worker>.<subdomain>.workers.dev` (or the Worker's *Cloudflare Access* toggle on its preview URLs). The
   production domain stays public.
4. **Pipeline access to protected previews:** Zero Trust → Access → Service Auth → create a *service token*, and add
   it to that Access application with the action *Service Auth*. Note its Client ID and Client Secret.
5. **API token:** My Profile → API Tokens → create one with *Account · Workers Scripts · Edit* (and *Account ·
   Account Settings · Read*), for this account only, with an expiry.

## Once, in GitHub

| Where | Name | Value |
|---|---|---|
| Repository variable | `DEPLOY_TARGET` | `cloudflare-workers` |
| Repository variables | `CLOUDFLARE_ACCOUNT_ID`, `WORKER_NAME` | the account ID and the Worker's `name` |
| Repository variable | `ACCESS_CLIENT_ID` | the service token's Client ID |
| Repository variables (optional) | `WRANGLER_CONFIG`, `SITE_DIR`, `SITE_BUILD_COMMAND` | defaults: `wrangler.jsonc` or `wrangler.json`, detected, detected |
| Secret in environments `preview` and `production` | `DEPLOY_TOKEN` | the API token |
| Secret in environments `preview` and `production` | `PROTECTION_BYPASS_SECRET` | the service token's Client Secret |
| Repository variable, once live | `PRODUCTION_URL` | `https://www.client.example` |

The config's `assets.directory` is replaced by the built site, so point `SITE_DIR` at the build output. Secrets of
the Worker itself (API keys it uses) stay in Cloudflare (`wrangler secret put`): every new version keeps them.

## How it maps to the road

| Road step | On Cloudflare Workers |
|---|---|
| Preview per pull request | a version with the alias `pr-<n>`, no production traffic; the alias is reused, not deleted |
| Release: start without traffic | a version with the alias `release-candidate` |
| Release: check, then switch | the pipeline reads `version.json` on the candidate's address, then `wrangler versions deploy <id>@100%` |
| Rollback | `wrangler rollback` to the previous version, which Cloudflare keeps |

**Previews are real.** A version uses the Worker's live bindings and secrets, also as a preview: a form sent on a
preview stores data and sends mail like production. Keep previews behind Access, or set `PREVIEWS=off`.
