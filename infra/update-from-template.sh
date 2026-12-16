#!/usr/bin/env bash
# Bring the latest paved-road version into this app repository as a pull request. Run it in a clean clone of the
# app's repository, by someone who can read the template. Nothing changes until the client reviews and merges the PR,
# which goes through the same checks and code owners as any other change.
#
#   ./infra/update-from-template.sh            # to the latest version
#   TEMPLATE_REF=v0.6.0 ./infra/update-from-template.sh
#
# Conflicts (a file the app changed that the template changed too) appear as conflict markers in the PR: resolve them
# on the branch before merging. The checks fail while markers are left.
set -euo pipefail

[ -f .copier-answers.yml ] || { echo "No .copier-answers.yml here: run this in the root of an app made from the template." >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Commit or stash your changes first." >&2; exit 1; }
if command -v copier >/dev/null; then COPIER=(copier)
elif command -v uvx >/dev/null; then COPIER=(uvx copier)
elif command -v pipx >/dev/null; then COPIER=(pipx run copier)
else echo "Install Copier first (pipx install copier, or uv tool install copier)." >&2; exit 1; fi

from=$(sed -n 's/^_commit: *//p' .copier-answers.yml)
git switch -q main && git pull -q --ff-only
branch="chore/paved-road-update-$(date +%Y%m%d)"
git switch -q -c "$branch"
gh auth setup-git >/dev/null
ref=(); [ -n "${TEMPLATE_REF:-}" ] && ref=(--vcs-ref "$TEMPLATE_REF")
"${COPIER[@]}" update --defaults --conflict inline ${ref[@]+"${ref[@]}"}
to=$(sed -n 's/^_commit: *//p' .copier-answers.yml)

if [ "$from" = "$to" ] && [ -z "$(git status --porcelain)" ]; then
  echo "Already on the latest version ($to)."; git switch -q main; git branch -q -D "$branch"; exit 0
fi
git add -A
git commit -q -m "chore: update the paved road from $from to $to"
git push -q -u origin "$branch"
conflicts=$(git grep -l '^<<<<<<< ' || true)
gh pr create --title "chore: update the paved road from $from to $to" --body "$(cat <<BODY
Template update from **$from** to **$to**. What changed and why: see \`CHANGELOG.md\` in this pull request.

${conflicts:+Conflicts to resolve on this branch before merging:
$(printf -- '- \`%s\`\n' $conflicts)
}
Review it like any other change: the checks and code owners apply as usual.
BODY
)"
