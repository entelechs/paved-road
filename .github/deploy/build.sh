#!/usr/bin/env bash
# Build what goes live, in a job without any credentials. What it builds depends on the adapter (kind.sh):
#   container  the image app:local from $APP_DIR/Dockerfile (with SAVE=1 also saved to $OUT/image.tar.gz)
#   site       the static files in $OUT/site, plus version.json so the pipeline can tell which commit is live
#
#   DEPLOY_TARGET=vercel APP_DIR=. VERSION=abc1234 OUT=build .github/deploy/build.sh
#
# Site settings (variables or environment):
#   SITE_BUILD_COMMAND  default: install with the lock file's package manager, then `run build` if package.json has it
#   SITE_DIR            the build's output folder inside APP_DIR; default: the first of dist, build, out, public, site
# A site build never sees secrets. Public build settings (an API address, an analytics id) belong in the repository.
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
APP_DIR=${APP_DIR:-.}
OUT=${OUT:-build}
: "${VERSION:?set VERSION (the short commit id)}"
kind=$("$HERE/kind.sh")
mkdir -p "$OUT"

if [ "$kind" = container ]; then
  docker build --build-arg "APP_VERSION=$VERSION" -t app:local "$APP_DIR"
  if [ "${SAVE:-0}" = 1 ]; then docker save app:local | gzip > "$OUT/image.tar.gz"; fi
  echo "Built the image app:local ($VERSION)."
  exit 0
fi

out_abs=$(cd "$OUT" && pwd)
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
