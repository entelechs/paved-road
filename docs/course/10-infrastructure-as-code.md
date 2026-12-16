# 10. Infrastructure as code

**Tag:** v0.7.0 · **Files:** `infra/azure-container-apps/*.bicep`, `apply.sh`, `settings.env`,
`.github/workflows/infra-drift.yml`

## From a script to a description

Until now `setup.sh` was a list of commands: run once, then nobody knows whether Azure still looks like that. Someone
raises a limit in the portal, deletes an alert, gives a colleague rights "just for today", and the script no longer
tells the truth.

Now the Azure resources are **described** in two Bicep files: what should exist, not how to make it. `apply.sh` makes
Azure match the files, as often as you like. A weekly check compares Azure with the files and reports every
difference.

```mermaid
flowchart LR
  F[preview.bicep<br/>prod.bicep<br/>settings.env] -->|pull request,<br/>review| M[main]
  M -->|Owner runs<br/>WHAT_IF=1 apply.sh, then apply.sh| AZ[(Azure)]
  AZ -->|every Monday| D{Same as<br/>the files?}
  D -->|yes| OK[Green]
  D -->|no| I[Drift issue:<br/>bring it into the files,<br/>or undo it]
  P[Change by hand<br/>in the portal] -.-> AZ
```

## What is in the files, and what is not

| In the Bicep files | Not in them, and why |
|---|---|
| resource groups' contents: registry, logs, Container Apps environments, identities and their trust in GitHub, every role, alerts, budgets | **the production app's image and traffic**: the release workflow owns those, or every release would look like drift and a redeploy could put an old version live |
| | **the Entra sign-in for previews**: Entra is not a resource group; `setup.sh` makes it once |

Two files, one per resource group, on purpose: the drift check for production logs in as the release identity, which
can only see production; the preview check uses the preview identity. No new identity with wide rights is needed.

## Making a change

```mermaid
sequenceDiagram
  actor Dev
  actor Owner as Azure Owner
  participant GH as GitHub
  participant AZ as Azure
  Dev->>GH: PR: BUDGET_PROD=300 in settings.env
  GH->>GH: checks, reviewer (infra/ is code-owned)
  GH->>GH: merge
  Owner->>AZ: WHAT_IF=1 ./apply.sh
  AZ-->>Owner: Modify budgets/budget-rg-shop-prod
  Owner->>AZ: ./apply.sh
  Note over GH,AZ: Monday: drift check green
```

`apply.sh` needs an Owner because it manages role assignments; the pipeline's identities deliberately cannot. That
keeps "who may change rights" with people.

## Rolling back infrastructure

The files are in Git, so the infrastructure has history too. To go back: `git revert` the change in a pull request,
merge, run `apply.sh`. Template versions work the same way: `git switch --detach v0.6.0` shows the infrastructure as it
was then.

## Other providers

The Bicep files cover Azure. Cloud Run and the VM keep their set-up scripts for now; the same pattern there would use
Terraform or OpenTofu.

## Exercises

1. Run `WHAT_IF=1 ./infra/azure-container-apps/apply.sh` against your practice subscription. What would change?
2. In the portal, change the log retention of `log-<app>` to 60 days. Run the *Infrastructure drift* workflow. What
   does the issue say? Undo it with `apply.sh`.
3. Raise `BUDGET_PREVIEW` through a pull request and apply it. Which file did you change, and who had to approve?
4. Why is the app's image not in `prod.bicep`? What would go wrong if it were?
