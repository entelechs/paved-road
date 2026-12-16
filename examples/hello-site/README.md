# hello-site

The smallest website on the paved road: `npm run build` copies `src/` to `dist/`. A real site runs its framework
there (Astro, Vite, Eleventy, a Next.js static export).

With `DEPLOY_TARGET=vercel` or `cloudflare-pages`, the pipeline builds it without credentials, adds `version.json`,
scans the files for secrets, and hands exactly those files to the platform. The template's self-test builds it on
every pull request. Client copies do not get this folder.

```bash
DEPLOY_TARGET=vercel APP_DIR=examples/hello-site VERSION=local OUT=/tmp/site .github/deploy/build.sh   # from the repo root
```
