# CLAUDE.md

The team's rules live in AGENTS.md, shared by every AI tool and by the AI review:

@AGENTS.md

## Claude Code in this repository

- `.claude/settings.json` asks before `git push` and before fetching web pages, and blocks reading `.env` files and
  editing the workflows. On company laptops IT's `managed-settings.json` adds the sandbox and wins over everything
  (`templates/claude/`).
- In a pull request, anyone with write access can ask `@claude` for a fix or an explanation (`claude.yml`), or
  `@kimi`, `@deepseek`, ... for the same agent with another model. It pushes to the PR branch only, and the same
  checks and reviewers apply.
- With `AI_FIX=true`, a failing check on a pull request starts `ai-fix.yml`: Claude fixes the cause in application
  code only, and the workflow commits it with an explanation. Pipeline files are refused.
