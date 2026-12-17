# 12. Websites and apps on a platform

**Tag:** v0.10.0 · **Files:** `.github/deploy/build.sh`, `.github/deploy/kind.sh`, `.github/deploy/vercel/`,
`.github/deploy/cloudflare-pages/`, `infra/vercel/`, `infra/cloudflare-pages/`, `examples/hello-site/`

## Do websites need the road at all?

Vercel, Netlify and Cloudflare Pages already do much of what lessons 3 and 4 built: a preview for every change,
instant switches, rollback to any earlier deployment. For a website, rebuilding that ourselves would be waste.

What they do **not** do is decide whether a change *may* go live. Connect a repository to Vercel and every merge to
`main` is live a minute later: no second reviewer, no secret scan, no check on invented packages, no record of who
released what. With AI writing more of the code, that is the part that matters.

```mermaid
flowchart LR
  subgraph Road [The road: may this go live?]
    R1[Checks and scans]
    R2[Review, code owners]
    R3[Release by an approver,<br/>four eyes]
    R4[Release tag,<br/>monthly evidence]
  end
  subgraph Platform [The platform: hosting]
    P1[Preview deployments]
    P2[Global hosting]
    P3[Instant promote<br/>and rollback]
  end
  R1 --> R2 --> R3 --> P3
  R2 -.preview.-> P1
  R3 --> R4
  P3 --> P2
```

So for a website the road keeps the protecting and hands the hosting to the platform.

## How it works

Every adapter says what it deploys, in a file next to it: `container` or `site`. For a site:

```mermaid
sequenceDiagram
  participant B as Build job (no credentials)
  participant D as Deploy job
  participant P as Vercel / Cloudflare Pages
  B->>B: npm ci, npm run build
  B->>B: add version.json, scan the files for secrets
  B->>D: the folder, as an artifact
  D->>P: deploy exactly these files (no build on the platform)
  P-->>D: an address, not yet on the domain
  D->>P: GET /version.json shows this commit?
  D->>P: promote: now on the domain
  Note over D,P: rollback: back to the previous deployment, which the platform keeps
```

Two details matter:

- **Nothing is rebuilt on the platform.** The files that passed the checks are the files that go live. On Vercel
  they are deployed with `--prebuilt`; on Cloudflare Pages they are uploaded as they are.
- **The platform's own Git deploys are switched off.** Otherwise the platform would publish every merge and skip the
  release approval. The set-up checklists in `infra/vercel/` and `infra/cloudflare-pages/` start with this.

## Website or app?

| It has... | Then |
|---|---|
| only pages, images, scripts that run in the browser | a website: `vercel` or `cloudflare-pages` |
| a server, a database, sign-in, personal data, an API | an app: a container target, so data and secrets stay in the client's own cloud |

Forms on a website usually post to a separate service or API. That service is an app, with its own repository on
the road.

## A website with a Worker (v0.15.0)

Some websites need a little server code: a contact form, a booking page, redirects, security headers. On Cloudflare
that code runs in a Worker next to the files, with KV or email as bindings. `DEPLOY_TARGET=cloudflare-workers` puts
it on the road:

- the build job (no credentials) builds the files and bundles the Worker into `build/worker`;
- every pull request gets a Worker **version** with the alias `pr-<n>`, behind Cloudflare Access;
- a release uploads a version with the alias `release-candidate`, checks `version.json` on it, then gives that exact
  version 100% of traffic; rollback goes back to an earlier version in seconds.

One thing to know: a version uses the Worker's live bindings and secrets, so a form sent on a preview is real.
Checklist: `infra/cloudflare-workers/`.

## Apps on a platform (v0.11.0)

The same split works for full apps when the client has no cloud of its own:

| Platform | Kind | Who builds | How it switches |
|---|---|---|---|
| Vercel, `DEPLOY_KIND=source` | source | Vercel, from the approved commit | production deployment without the domain, checked, then promoted |
| Render | container | the pipeline (scanned image, by digest) | Render switches after `/health` answers |
| Fly.io | container | the pipeline (scanned image, by digest) | blue/green after the health check |

Render and Fly.io switch traffic themselves during the deploy, after their own health check. The pipeline checks the
new version right after, and goes back to the previous one on its own if that check fails.

**Previews:** on Vercel the platform can make them itself (`PREVIEWS=platform`) while production stays with the
pipeline. Render and Fly.io previews are public, so confidential apps use `PREVIEWS=off`.

**When to pick the client's own cloud instead:** when the data must stay in the client's tenant, under their contracts
and their IT's control. That is why Leolux runs on Azure.

## Exercises

1. Build `examples/hello-site` the way the pipeline does:
   `DEPLOY_TARGET=vercel APP_DIR=examples/hello-site VERSION=test OUT=/tmp/s .github/deploy/build.sh`. What did it add?
2. Read `infra/vercel/README.md` step 1. What would happen on the first merge if you skipped it?
3. Run `.github/deploy/test/platform-adapters.sh` and read what it proves. What can it *not* prove?
4. A client wants a contact form on their Vercel site that stores submissions. Which parts go where, and why?
5. On Render, the check after the switch fails. Follow `release.yml`: which step brings the old version back?
