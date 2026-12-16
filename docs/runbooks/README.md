# Runbooks

What to do when it matters. Each page fits on a screen and starts with the first thing to do.

| Situation | Runbook | First step |
|---|---|---|
| production is down, wrong or unsafe | [incident.md](incident.md) | open an incident issue, then **Rollback** if a release may be the cause |
| an alert mail or issue arrived | [alerts.md](alerts.md) | look the alert up in the table |
| data must come back, or the quarterly drill is due | [backup-restore.md](backup-restore.md) | restore to a *separate* copy, never over production |
| a column or table must be renamed or removed | [database-changes.md](database-changes.md) | add first, release, remove later with `db-contract` |

Fill in the contacts table in `incident.md` before the first release.
