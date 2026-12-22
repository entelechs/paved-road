#!/usr/bin/env bash
# Apply the repository, pull request and release settings to a repository in one go.
# Safe to run again: it updates what exists. Needs `gh` signed in as an admin of the repository.
#
#   GH_REPO=<org>/<repo> REVIEWERS=1 RELEASE_APPROVERS=alice,bob ./infra/github-settings.sh
#
# Settings (environment variables, all optional):
#   REVIEWERS=1             human approvals a pull request needs before merging (the author never counts);
#                           0 = a one-person team: no approvals and no code-owner review (checks still required)
#   RELEASE_APPROVERS=a,b   GitHub logins who may run Release and Rollback
#   SIGNED_COMMITS=true     only signed (verified) commits on main
#   FOUR_EYES=false         allow releasing your own changes (one-person teams only; default: not allowed)
#   SECURITY_REVIEW_PATHS   comment only; who must review what is set in .github/CODEOWNERS
#
# Rulesets on private repositories need GitHub Team (or higher) for the organisation.
set -euo pipefail

: "${GH_REPO:?set GH_REPO=owner/repo}"
REVIEWERS=${REVIEWERS:-1}
HERE=$(cd "$(dirname "$0")/.." && pwd)
say() { printf '\n\033[1m== %s\033[0m\n' "$*"; }
gh api "repos/$GH_REPO" --jq .full_name >/dev/null

say "1. Merging: squash only, PR title becomes the commit, branches deleted after merge"
gh api -X PATCH "repos/$GH_REPO" --silent \
  -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false \
  -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=PR_BODY \
  -F delete_branch_on_merge=true -F allow_update_branch=true -F allow_auto_merge=false

say "2. Actions: read-only token by default; workflows and bots can never approve a pull request"
gh api -X PUT "repos/$GH_REPO/actions/permissions/workflow" --silent \
  -f default_workflow_permissions=read -F can_approve_pull_request_reviews=false
# a pull request from a fork waits for a maintainer before its workflows run
gh api -X PUT "repos/$GH_REPO/actions/permissions/fork-pr-contributor-approval" --silent \
  -f approval_policy=all_external_contributors 2>/dev/null || echo "  (fork approval setting not available here; skipped)"

say "3. Branch rules for main ($REVIEWERS approval(s), code owners, all checks green) and immutable release tags"
apply_ruleset() { # apply_ruleset JSON: create or update the ruleset with that name
  local json=$1 name id
  name=$(jq -r .name <<<"$json")
  id=$(gh api "repos/$GH_REPO/rulesets" --jq ".[] | select(.name == \"$name\") | .id" | head -1)
  if [ -n "$id" ]; then echo "$json" | gh api -X PUT "repos/$GH_REPO/rulesets/$id" --input - --silent && echo "  updated: $name"
  else echo "$json" | gh api -X POST "repos/$GH_REPO/rulesets" --input - --silent && echo "  created: $name"; fi
}
# several apps (apps.yml): CI runs per app, and the one check "CI · all apps" stands for all of them
apps=false; [ -f "$HERE/apps.yml" ] && apps=true
ruleset=$(jq --argjson n "$REVIEWERS" --arg signed "${SIGNED_COMMITS:-false}" --arg apps "$apps" '
  (.rules[] | select(.type == "pull_request") | .parameters.required_approving_review_count) = $n
  # zero reviewers (one-person team): no rule may still wait for another person to approve, or nothing can ever merge
  | if $n == 0 then (.rules[] | select(.type == "pull_request") | .parameters) |=
      (.require_code_owner_review = false | .require_last_push_approval = false
       | .require_extra_approval_for_unattributed_changes = false) else . end
  | if $signed == "true" then .rules += [{"type": "required_signatures"}] else . end
  | if $apps == "true" then (.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks) |=
      ([.[] | select(.context != "Build · lint · tests" and .context != "What goes live · build and scan")] + [{"context": "CI · all apps"}])
    else . end' \
  "$HERE/.github/rulesets/main.json")
apply_ruleset "$ruleset"
apply_ruleset "$(cat "$HERE/.github/rulesets/release-tags.json")"   # the audit trail cannot be moved or deleted

say "4. Environment 'production': only main may deploy"
gh api -X PUT "repos/$GH_REPO/environments/production" --silent --input - <<'JSON'
{ "deployment_branch_policy": { "protected_branches": false, "custom_branch_policies": true } }
JSON
gh api "repos/$GH_REPO/environments/production/deployment-branch-policies" --jq '.branch_policies[].name' \
  | grep -qx main || gh api -X POST "repos/$GH_REPO/environments/production/deployment-branch-policies" \
  -f name=main -f type=branch --silent

say "4b. Environment 'preview': for pull requests; holds only preview settings and secrets"
gh api -X PUT "repos/$GH_REPO/environments/preview" --silent

say "5. Security alerts: Dependabot alerts and security fixes, secret scanning with push protection"
gh api -X PUT "repos/$GH_REPO/vulnerability-alerts" --silent
gh api -X PUT "repos/$GH_REPO/automated-security-fixes" --silent
gh api -X PATCH "repos/$GH_REPO" --silent --input - <<'JSON' 2>/dev/null \
  || echo "  secret scanning needs GitHub Secret Protection on private repos; gitleaks in CI covers it meanwhile"
{ "security_and_analysis": { "secret_scanning": { "status": "enabled" }, "secret_scanning_push_protection": { "status": "enabled" } } }
JSON

[ -z "${FOUR_EYES:-}" ] || gh variable set FOUR_EYES --repo "$GH_REPO" --body "$FOUR_EYES"
if [ -n "${RELEASE_APPROVERS:-}" ]; then
  say "6. Release approvers: $RELEASE_APPROVERS"
  gh variable set RELEASE_APPROVERS --repo "$GH_REPO" --body "$RELEASE_APPROVERS"
fi

say "7. Labels the road uses"
gh label create db-contract --repo "$GH_REPO" --force --color B60205 \
  --description "Removes or renames in the database; only after the expand step is live everywhere" >/dev/null
gh label create incident --repo "$GH_REPO" --force --color D93F0B --description "Production incident" >/dev/null
gh label create drift --repo "$GH_REPO" --force --color FBCA04 --description "Cloud differs from the infrastructure files" >/dev/null
gh label create restore-drill --repo "$GH_REPO" --force --color 0E8A16 --description "Quarterly restore drill" >/dev/null

if ! gh api "repos/$GH_REPO/contents/.github/CODEOWNERS" --silent 2>/dev/null; then
  echo "::warning:: $GH_REPO has no .github/CODEOWNERS: code-owner review then protects nothing. Make the repository"
  echo "  with new-repo.sh, or for an existing app run Copier into it (infra/README.md), which writes it."
fi

say "Done. Check by hand:"
cat <<EOF
  - .github/CODEOWNERS has real logins (placeholders block every merge: nobody can approve as @CLIENT-OWNER).
  - Settings → Rules → Rulesets → "main: protected": the required checks appear after the first PR has run them.
  - Settings → Collaborators: outside reviewers with Write, not Admin.
  - Deploy settings go in the environments, not the repository: Settings → Environments → preview / production
    (DEPLOY_TARGET may stay a repository variable). The provider's setup script prints them.
EOF
