# Render set-up (`DEPLOY_TARGET=render`)

For apps with a server, a database or sign-in, when the client has no cloud of its own and wants a managed platform.
The pipeline builds and scans the container image and pushes it to a registry. Render runs exactly that image, by
digest. Render's own Git builds stay off, so nothing goes live without the release approval.

## Once, in the registry

Pick the registry the image goes to, usually GitHub Container Registry (`ghcr.io/<org>/<app>`).
- A token that may **push** (GitHub: a fine-grained token or classic PAT with `write:packages`). It goes to GitHub as `REGISTRY_PASSWORD`.
- A token that may **pull** (`read:packages`). It goes to Render as a registry credential.

## Once, in Render (about 15 minutes)

1. **Registry credential:** Workspace Settings → Registry Credentials → add the pull token.
2. **Service:** New → Web Service → *Existing image*, image `ghcr.io/<org>/<app>:<any tag>` with that credential.
   Region *Frankfurt* for EU data. Port = the app's `PORT` (8080).
3. **Health check path:** Settings → Health Check Path → `/health`. Render then moves traffic only after the new version
   answers, which is the blue/green the pipeline relies on.
4. **Settings and secrets of the app:** Environment → add them here, not in GitHub.
5. **Auto-deploy:** off (Settings → Auto-Deploy → No). The pipeline deploys.
6. **API key:** Account Settings → API Keys → create one; note the service ID (`srv-...`) from the service URL.
7. **Domain:** Settings → Custom Domains.

## Once, in GitHub

| Where | Name | Value |
|---|---|---|
| Repository variable | `DEPLOY_TARGET` | `render` |
| Repository variables | `RENDER_SERVICE_ID`, `REGISTRY_IMAGE`, `REGISTRY_USER` | `srv-...`, `ghcr.io/<org>/<app>`, the token's user |
| Repository variable | `PREVIEWS` | `off` if the app must stay private before release (see below) |
| Secret in environments `preview` and `production` | `DEPLOY_TOKEN` | the Render API key |
| Secret in environments `preview` and `production` | `REGISTRY_PASSWORD` | the push token |
| Repository variable, once live | `PRODUCTION_URL` | `https://app.client.example` |

## How it maps to the road

| Road step | On Render |
|---|---|
| Preview per pull request | a Render *service preview* of the image, named `<app>-pr-<n>`, deleted when the PR closes |
| Release | a deploy of the new image by digest; Render switches traffic only after `/health` answers |
| Check | the pipeline checks production for the new version right away; if that fails it rolls back on its own |
| Rollback | Render's rollback to the previous deploy |

**Previews are public on Render:** it has no sign-in in front of a service. For internal tools or unreleased features,
set `PREVIEWS=off`, or let the app itself require sign-in on previews. Otherwise set `PREVIEW_PUBLIC=true`.
