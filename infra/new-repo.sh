#!/usr/bin/env bash
# Create an app repository in the client's own GitHub organisation, as an independent copy of this template.
# The copy has no fork link and no tie to the template: the client owns it outright (MIT license), and nothing in it
# calls back to the template repository. Needs `gh` signed in as someone who may create repositories in that org.
#
#   NEW_REPO=<client-org>/<app> ./infra/new-repo.sh
#
# Settings (environment variables, all optional):
#   TEMPLATE=entelechs/paved-road   the template to copy from
#   VISIBILITY=private              private (default) or internal
#   then the settings of infra/github-settings.sh (REVIEWERS, RELEASE_APPROVERS, ...), applied right after.
set -euo pipefail

: "${NEW_REPO:?set NEW_REPO=client-org/app}"
TEMPLATE=${TEMPLATE:-entelechs/paved-road}
VISIBILITY=${VISIBILITY:-private}
case "$VISIBILITY" in private|internal) ;; *) echo "VISIBILITY must be private or internal" >&2; exit 1 ;; esac
HERE=$(cd "$(dirname "$0")" && pwd)

if gh api "repos/$NEW_REPO" --silent 2>/dev/null; then
  echo "$NEW_REPO already exists. For an existing app, copy the files in by hand (README, 'Using it for a new app')." >&2
  exit 1
fi

echo "== Creating $NEW_REPO ($VISIBILITY) from $TEMPLATE"
gh repo create "$NEW_REPO" "--$VISIBILITY" --template "$TEMPLATE" --clone=false
# GitHub fills a repository from a template in the background; wait until main exists.
for _ in $(seq 1 30); do
  gh api "repos/$NEW_REPO/branches/main" --silent 2>/dev/null && break
  sleep 2
done

echo "== Applying the pull request and release rules"
GH_REPO="$NEW_REPO" "$HERE/github-settings.sh"

cat <<NEXT

Done: https://github.com/$NEW_REPO is the client's own repository.
Next, in a clone of it: add the Dockerfile and GET /health (templates/), real logins in .github/CODEOWNERS,
the app's own rules at the top of CLAUDE.md, then run the provider set-up in infra/<target>/.
NEXT
