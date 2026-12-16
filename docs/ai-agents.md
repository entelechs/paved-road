# AI agents on the road

Two kinds of AI work on pull requests here, and they are treated differently:

| | Who | How it shows on GitHub |
|---|---|---|
| **Reviewing** | any model: Claude, GPT, Gemini, Kimi, DeepSeek, GLM, Qwen, self-hosted, several side by side (`ai-review.yml`) | one comment from GitHub Actions, each finding labelled with the model that raised it |
| **Changing code** | only the official GitHub App of an AI vendor | commits and replies under that vendor's own name |

A model without an official GitHub App (Kimi, DeepSeek, GLM, Qwen, MiniMax, Mistral, ...) reviews, but never pushes
code. Every commit shows who really made it.

## The official agents

| AI | App / bot | What it does on GitHub |
|---|---|---|
| Anthropic Claude | Claude GitHub App (`claude[bot]`) | `@claude` in comments, fixes and commits; built into this road (`claude.yml`, `ai-fix.yml`) |
| OpenAI Codex | ChatGPT Codex connector | `@codex` in pull requests, code review, opens pull requests |
| GitHub Copilot | Copilot coding agent | assign an issue to Copilot, `@copilot` in pull requests, code review; you can pick a model (GPT, Claude, Gemini) |
| Google | Gemini Code Assist and Jules | Gemini reviews pull requests; Jules works in the background and opens pull requests |
| Cognition Devin | Devin app | works on issues, opens pull requests |
| Cursor | Bugbot and background agents | reviews and branches |
| Amazon | Amazon Q Developer app | reviews and issue-to-pull-request |

GitHub's **Agent HQ** brings several of these into GitHub itself with a Copilot subscription (Claude and Codex since
February 2026, more announced). Names and features change quickly: check the vendor's page before you install one.

## Turning one on

1. The organization owner installs the vendor's GitHub App (GitHub Marketplace or the vendor's site), for **selected
   repositories** only, not all.
2. The vendor's account is the client's, not Entelech's, so the client owns the access and can switch it off.
3. Check the vendor's data terms: where code is processed, and that API and business data is not used for training.
4. Nothing to change in the repository: every agent below reads `AGENTS.md` (Claude through `CLAUDE.md`).

Pick one or two, not all: two agents on one pull request get in each other's way. Claude is built in; Copilot fits a
client that already pays for Copilot Business; Codex one that has ChatGPT Business or Enterprise.

## How the road keeps every agent in line

The same rules apply to an agent as to a new colleague, enforced by GitHub, not by the agent:

| Rule | Where |
|---|---|
| An agent cannot merge, release or roll back | rulesets on `main` with no bypass; releases only by `RELEASE_APPROVERS` |
| A person approves every change, after the agent's last push | `require_last_push_approval` in `.github/rulesets/main.json` |
| Approvals by bots and AI agents do not count | the monthly report counts only people; code owners are people |
| Pipeline, hosting and sensitive code need the named reviewer | `.github/CODEOWNERS` |
| Every check runs on the agent's commits | the same workflows; for Copilot, a person clicks *Approve and run workflows* the first time (GitHub's default) |
| The same instructions for every agent | `AGENTS.md`: the app, the security rules, "do not weaken the pipeline" |
| No two AIs on one pull request | `ai-fix.yml` skips pull requests opened by a bot or an agent app |
| Evidence | the monthly report shows which changes each agent opened, and who approved them |

## Telling the report about another agent

The report recognizes the apps above by their login. For another one, add its login to the repository variable
`AI_AGENT_LOGINS`, e.g. `acme-ai[bot]`.
