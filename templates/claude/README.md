# Claude Code rules

Two layers, so a laptop and the pipeline follow the same rules.

| File | Where it goes | Who can change it |
|---|---|---|
| `managed-settings.json` (this folder) | every developer machine, rolled out by IT: inside the WSL2 distribution (where Claude Code runs) and on Linux at `/etc/claude-code/managed-settings.json`; on macOS at `/Library/Application Support/ClaudeCode/managed-settings.json`; for native Windows see the current path in the Claude Code settings documentation | IT only; it overrides everything below |
| `.claude/settings.json` (repository root) | each app repository, from the template | through a pull request; `/.claude/` needs the reviewer |

Before rolling out `managed-settings.json`: set `forceLoginOrgUUID` to the client's Claude organisation ID, add the
client's own package mirrors to `sandbox.network.allowedDomains`, and test on one laptop with `/status` in Claude Code.

The sandbox works on macOS, Linux and WSL2, not on native Windows; `failIfUnavailable` stops Claude Code where it
cannot run sandboxed. On native Windows, leave the sandbox section out and rely on approving each command.
