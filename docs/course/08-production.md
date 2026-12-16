# 8. Running in production

**Tag:** v0.5.0 · **Files:** `infra/*/setup.sh`, `docs/runbooks/`, `.github/workflows/restore-drill.yml`,
`.github/ISSUE_TEMPLATE/incident.md`

Getting something live is half the job. This step adds what keeps it healthy afterwards: knowing when it breaks,
knowing what it costs, being able to get data back, and knowing what to do when things go wrong.

```mermaid
flowchart LR
  subgraph Know [Know when it breaks]
    H[Health check<br/>every 15 min]
    A[Cloud alerts<br/>errors, restarts]
    L[Logs<br/>kept 90 days]
  end
  subgraph Cost [Know what it costs]
    B[Budgets<br/>mail at 80% and 100%]
  end
  subgraph Recover [Get it back]
    BK[Backups<br/>point-in-time]
    RD[Restore drill<br/>every quarter]
  end
  subgraph Act [Act]
    I[Incident procedure<br/>rollback first]
  end
  H & A --> I
  L --> I
```

## Alerts and logs

The Azure set-up now creates an action group that mails `ALERT_EMAIL` (use a shared mailbox, not one person), an alert
when the production app returns more than 10 server errors in 5 minutes, and one when it keeps restarting. Logs go to
Log Analytics and are kept 90 days (`LOG_RETENTION_DAYS`). `docs/runbooks/alerts.md` says what each alert means and
the first thing to do.

## Budgets

Previews cost almost nothing because they scale to zero, but a forgotten one, a loop, or unexpected traffic can still
run up a bill. The set-up creates a monthly budget per resource group (`BUDGET_PROD`, `BUDGET_PREVIEW`) that mails at
80% and 100% of actual cost. On Google Cloud, set `BILLING_ACCOUNT` and `BUDGET`. A budget warns; it never stops the
app.

## Backups and the restore drill

The pipeline rebuilds code and images from Git; it cannot rebuild data. `docs/runbooks/backup-restore.md` lists what
to back up and how. The *Restore drill* workflow opens an issue every quarter with a checklist: restore to a separate
copy, start the app against it, check, time it, delete it. The time you write down is your real recovery time.

## Incidents

`docs/runbooks/incident.md` is one page: open an issue, **stop the damage first** (rollback is safe and takes seconds),
tell the people affected, fix through a normal pull request, and review without blame. It includes the GDPR rule: a
notifiable data breach goes to the Autoriteit Persoonsgegevens within 72 hours.

## Exercises

1. Fill in the contacts table in `docs/runbooks/incident.md` for your team. Who is the backup lead?
2. Run the *Restore drill* workflow by hand. Read the issue it opened. What would you need to do it for real?
3. In the Azure portal, find the budget on the preview resource group. Lower it to 1 and wait for the mail.
4. Break the practice app on purpose (make `/health` return 500), release, and time how long until you hear about it.
