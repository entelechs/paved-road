# Rules for people and AI working in this repository

The AI review and Claude Code read this file as the team's standards. Keep it short and true; add what is specific to
this app (who its users are, what data it touches) at the top.

## Security
- Every page and API call checks who the user is and what they may see, on the server, not only in the UI.
- No passwords, keys or connection strings in the code or in images. They come from environment variables that the
  hosting fills from its vault.
- Never build SQL, URLs or shell commands from user input by gluing strings together. Use parameters.
- Personal data: only what the app needs, never in logs.
- Other systems (ERP, CRM, payments) only through their agreed API, with the least rights that work.

## Changes
- Small pull requests, one subject each. Say in the description what changes for the user.
- Every bug fix comes with a test that fails without the fix.
- `GET /health` stays public, fast and free of secrets; it returns the version (`APP_VERSION`).
- A database change must work with the previous version of the code too (the previous version keeps running during a
  release and a rollback).
