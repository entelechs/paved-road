# Cloudflare Pages set-up (`DEPLOY_TARGET=cloudflare-pages`)

For static websites, when the client's domain is already on Cloudflare or they want Cloudflare's network and Access.
The pipeline builds the site, checks it, and uploads exactly those files with `wrangler pages deploy`.
For an app with a server or a database, use a container target instead (see the main README).

## Once, in Cloudflare (about 10 minutes)

1. **Project:** Workers & Pages → Create → Pages → *Upload assets* (Direct Upload), named like the app. Do **not**
   connect Git: the pipeline deploys, so every release goes through the approval. The production branch is `main`.
2. **Preview protection:** the project → Settings → *Enable access policy* for preview deployments. Cloudflare Access
   then asks for a sign-in on every `*.<project>.pages.dev` preview; the production domain stays public.
3. **Pipeline access to protected previews:** Zero Trust → Access → Service Auth → create a *service token*, and add
   it to the preview Access policy with the action *Service Auth*. Note its Client ID and Client Secret.
4. **API token:** My Profile → API Tokens → create one with *Account · Cloudflare Pages · Edit*, for the client's
   account only, with an expiry.
5. **Domain:** the project → Custom domains → the production domain.

## Once, in GitHub

| Where | Name | Value |
|---|---|---|
| Repository variable | `DEPLOY_TARGET` | `cloudflare-pages` |
| Repository variables | `CLOUDFLARE_ACCOUNT_ID`, `PAGES_PROJECT` | the account ID and the project name |
| Repository variable | `ACCESS_CLIENT_ID` | the service token's Client ID |
| Repository variable (optional) | `PAGES_PRODUCTION_BRANCH`, `SITE_DIR`, `SITE_BUILD_COMMAND` | defaults: `main`, detected, detected |
| Secret in environments `preview` and `production` | `DEPLOY_TOKEN` | the API token |
| Secret in environments `preview` and `production` | `PROTECTION_BYPASS_SECRET` | the service token's Client Secret |
| Repository variable, once live | `PRODUCTION_URL` | `https://www.client.example` |

## How it maps to the road

| Road step | On Cloudflare Pages |
|---|---|
| Preview per pull request | the branch deployment `pr-<n>`, at `https://pr-<n>.<project>.pages.dev`, removed when the PR closes |
| Release: start without traffic | a deployment to the branch `release-candidate`, a preview that gets no production traffic |
| Release: check, then switch | the pipeline reads `version.json` on it, then deploys the same files to `main`; Pages stores files by content hash, so the bytes are identical |
| Rollback | Cloudflare's rollback to the previous production deployment |

Security headers go in a `_headers` file in the site output; the release step warns when they are missing.
