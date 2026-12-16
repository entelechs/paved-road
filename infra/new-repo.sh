#!/usr/bin/env bash
# Create an app repository in the client's own GitHub organisation, as an independent copy of this template.
# The copy has no fork link and no tie to the template: the client owns it outright (MIT license), and nothing in it
# calls back to the template repository at run time. Copier records which template version the copy started from
# (.copier-answers.yml), so improvements can later arrive as a pull request (infra/update-from-template.sh).
# Needs `gh` signed in as someone who may create repositories in that org and read the template, and Copier
# (`copier`, or `uvx`/`pipx` to run it).
#
#   NEW_REPO=<client-org>/<app> CLIENT_OWNER=@client-org/dev REVIEWER=@alice ./infra/new-repo.sh
#
# Settings (environment variables, all optional):
#   TEMPLATE=entelechs/paved-road   the template to copy from
#   TEMPLATE_REF=                   a version tag (default: the latest v* tag)
#   VISIBILITY=private              private (default) or internal
#   CLIENT_OWNER, REVIEWER, SECURITY_REVIEWER   GitHub logins or teams for CODEOWNERS (default: placeholders)
#   then the settings of infra/github-settings.sh (REVIEWERS, RELEASE_APPROVERS, ...), applied right after.
set -euo pipefail

: "${NEW_REPO:?set NEW_REPO=client-org/app}"
TEMPLATE=${TEMPLATE:-entelechs/paved-road}
VISIBILITY=${VISIBILITY:-private}
case "$VISIBILITY" in private|internal) ;; *) echo "VISIBILITY must be private or internal" >&2; exit 1 ;; esac
HERE=$(cd "$(dirname "$0")" && pwd)
APP=${NEW_REPO#*/}
if command -v copier >/dev/null; then COPIER=(copier)
elif command -v uvx >/dev/null; then COPIER=(uvx copier)
elif command -v pipx >/dev/null; then COPIER=(pipx run copier)
else echo "Install Copier first (pipx install copier, or uv tool install copier)." >&2; exit 1; fi

if gh api "repos/$NEW_REPO" --silent 2>/dev/null; then
  echo "$NEW_REPO already exists. For an existing app, copy the files in by hand (README, 'Using it for a new app')." >&2
  exit 1
fi

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
gh auth setup-git >/dev/null   # lets Copier read the template with your gh login, also if you use a private fork
ref=(); [ -n "${TEMPLATE_REF:-}" ] && ref=(--vcs-ref "$TEMPLATE_REF")

echo "== Copying $TEMPLATE into a new working tree"
"${COPIER[@]}" copy --defaults ${ref[@]+"${ref[@]}"} \
  --data "app_name=$APP" \
  --data "client_owner=${CLIENT_OWNER:-@CLIENT-OWNER}" \
  --data "reviewer=${REVIEWER:-@REVIEWER}" \
  --data "security_reviewer=${SECURITY_REVIEWER:-${REVIEWER:-@REVIEWER}}" \
  "https://github.com/$TEMPLATE.git" "$work/repo"
version=$(sed -n 's/^_commit: *//p' "$work/repo/.copier-answers.yml")

# the app's own README: written once, from then on the client's to change (template updates never touch it)
cat > "$work/repo/README.md" <<README
# $APP

_One sentence: what $APP does and for whom._

## Working on it

| Topic | Where |
|---|---|
| How a change goes live | [docs/pipeline.md](docs/pipeline.md): branch, pull request, checks, preview, review, release, rollback |
| Rules for people and AI agents | [AGENTS.md](AGENTS.md) |
| When something is wrong | [docs/runbooks/](docs/runbooks/) |

## Running it locally

_Commands to install, test and start the app._

---

Built on the [paved road](https://github.com/$TEMPLATE) $version. This repository and everything in it belongs to its
owner; the pipeline is MIT-licensed and has no tie to the template.
README

echo "== Creating $NEW_REPO ($VISIBILITY) and pushing the copy"
gh repo create "$NEW_REPO" "--$VISIBILITY" --description "$APP"
git -C "$work/repo" init -q -b main
git -C "$work/repo" add -A
git -C "$work/repo" commit -q -m "chore: start from the paved road $version"
git -C "$work/repo" remote add origin "https://github.com/$NEW_REPO.git"
git -C "$work/repo" push -q -u origin main

echo "== Applying the pull request and release rules"
GH_REPO="$NEW_REPO" "$HERE/github-settings.sh"

cat <<NEXT

Done: https://github.com/$NEW_REPO is the client's own repository, on paved road $version.
Next, in a clone of it: add the Dockerfile and GET /health (templates/), the app's own rules at the top of CLAUDE.md,
check .github/CODEOWNERS, then run the provider set-up in infra/<target>/.
NEXT
