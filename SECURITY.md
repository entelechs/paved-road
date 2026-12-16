# Security

This template is what keeps other people's apps safe, so a weakness in it matters. Thank you for reporting one.

## Reporting a vulnerability

Please **do not open a public issue**. Use GitHub's private reporting instead: the *Security* tab of this repository →
*Report a vulnerability*. Describe what is affected (workflow, script, adapter), how it can be abused, and, if you
can, a way to reproduce it.

What happens next:

- We confirm receipt within 3 working days.
- We assess it and tell you what we plan to do within 10 working days.
- A fix is released as a new version tag with a `CHANGELOG.md` entry, and credited to you if you want.

## Supported versions

Only the latest version tag receives fixes. Copies made from the template are owned by their organisations: after a
security release, they bring it in with `./infra/update-from-template.sh` (see the README).

## In scope

The workflows, scripts, adapters, rules and infrastructure files in this repository. Vulnerabilities in the tools it
uses (GitHub Actions, Trivy, Semgrep, cloud providers) go to those projects; tell us too if the template's way of
using them makes things worse.
