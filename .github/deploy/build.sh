#!/usr/bin/env bash
# Build what goes live, in a job without any credentials. What it builds depends on the adapter (kind.sh):
#   container  the image app:local from $APP_DIR/Dockerfile (with SAVE=1 also saved to $OUT/image.tar.gz)
#              Several apps (apps.yml) may set DOCKERFILE, BUILD_CONTEXT and BUILD_TARGET, and MIGRATE_TARGET: a second
#              stage built as app-migrate:local, for the app's migrate command
#   site       the static files in $OUT/site, plus version.json so the pipeline can tell which commit is live
#   source     the committed files of $APP_DIR in $OUT/source (git archive: nothing untracked, no .git); the platform
#              builds them and gives the app APP_VERSION, which it returns on /health
#
#   DEPLOY_TARGET=vercel APP_DIR=. VERSION=abc1234 OUT=build .github/deploy/build.sh
#
# Site settings (variables or environment):
#   SITE_BUILD_COMMAND  default: install with the lock file's package manager, then `run build` if package.json has it
#   SITE_DIR            the build's output folder inside APP_DIR; default: the first of dist, build, out, public, site
#   WRANGLER_CONFIG     cloudflare-workers only: the Worker's wrangler.jsonc or wrangler.json in APP_DIR (default: found)
#                       The Worker is bundled here too, into $OUT/worker, so the deploy job only uploads it.
# A site build never sees secrets. Public build settings (an API address, an analytics id) belong in the repository.
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
APP_DIR=${APP_DIR:-.}
OUT=${OUT:-build}
: "${VERSION:?set VERSION (the short commit id)}"
kind=$("$HERE/kind.sh")
mkdir -p "$OUT"

if [ "$kind" = container ]; then
  opts=(); [ -z "${DOCKERFILE:-}" ] || opts+=(-f "$DOCKERFILE")
  ctx=${BUILD_CONTEXT:-$APP_DIR}
  images=(app:local)
  docker build ${opts[@]+"${opts[@]}"} ${BUILD_TARGET:+--target "$BUILD_TARGET"} --build-arg "APP_VERSION=$VERSION" -t app:local "$ctx"
  if [ -n "${MIGRATE_TARGET:-}" ]; then
    docker build ${opts[@]+"${opts[@]}"} --target "$MIGRATE_TARGET" --build-arg "APP_VERSION=$VERSION" -t app-migrate:local "$ctx"
    images+=(app-migrate:local)
  fi
  if [ "${SAVE:-0}" = 1 ]; then docker save "${images[@]}" | gzip > "$OUT/image.tar.gz"; fi
  echo "Built ${images[*]} ($VERSION)."
  exit 0
fi

out_abs=$(cd "$OUT" && pwd)
if [ "$kind" = source ]; then
  rm -rf "$out_abs/source"; mkdir -p "$out_abs/source"
  tree=HEAD; [ "$APP_DIR" = . ] || tree="HEAD:${APP_DIR#./}"
  git archive --format=tar "$tree" | tar -x -C "$out_abs/source"
  echo "Packed the source of $APP_DIR at $VERSION: $(find "$out_abs/source" -type f | wc -l | tr -d ' ') files. The platform builds it."
  exit 0
fi
cd "$APP_DIR"
if [ -n "${SITE_BUILD_COMMAND:-}" ]; then
  bash -euo pipefail -c "$SITE_BUILD_COMMAND"
elif [ -f package.json ]; then
  if   [ -f pnpm-lock.yaml ]; then corepack enable && pnpm install --frozen-lockfile; pm=pnpm
  elif [ -f yarn.lock ];      then corepack enable && yarn install --immutable;      pm=yarn
  else npm ci; pm=npm; fi
  if node -e "process.exit(require('./package.json').scripts?.build ? 0 : 1)"; then "$pm" run build; fi
fi
dir=${SITE_DIR:-}
if [ -z "$dir" ]; then
  for d in dist build out public site; do [ -d "$d" ] && { dir=$d; break; }; done
fi
[ -n "$dir" ] && [ -d "$dir" ] || { echo "::error::No site output found. Set SITE_DIR to your build's output folder (inside APP_DIR)."; exit 1; }
[ -f "$dir/index.html" ] || echo "::warning::$dir has no index.html. Is SITE_DIR the right folder?"
rm -rf "$out_abs/site"
cp -R "$dir" "$out_abs/site"
printf '{"ok":true,"version":"%s"}\n' "$VERSION" > "$out_abs/site/version.json"
echo "Built the site from $APP_DIR/$dir: $(find "$out_abs/site" -type f | wc -l | tr -d ' ') files, version $VERSION."

if [ "$("$HERE/kind.sh" target)" = cloudflare-workers ]; then
  cfg=${WRANGLER_CONFIG:-}
  if [ -z "$cfg" ]; then for f in wrangler.jsonc wrangler.json; do [ -f "$f" ] && { cfg=$f; break; }; done; fi
  [ -n "$cfg" ] && [ -f "$cfg" ] || { echo "::error::No wrangler.jsonc or wrangler.json in $APP_DIR. Set WRANGLER_CONFIG."; exit 1; }
  case "$cfg" in *.json|*.jsonc) ;; *) echo "::error::WRANGLER_CONFIG must be a .json or .jsonc file, not $cfg."; exit 1 ;; esac
  rm -rf "$out_abs/worker"
  WRANGLER_SEND_METRICS=false npx --yes wrangler@4.174.0 deploy --dry-run -c "$cfg" --assets "$out_abs/site" --outdir "$out_abs/worker" >&2
  node "$HERE/cloudflare-workers/bundle-config.js" "$cfg" "$out_abs/worker"
  echo "Bundled the Worker from $APP_DIR/$cfg into $OUT/worker."
fi
