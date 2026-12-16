# Alerts: what each one means

| Alert | Comes from | Means | First step |
|---|---|---|---|
| GitHub issue "Production health check failed" | `monitor.yml`, every 15 minutes | `/health` did not answer | open the app; if down and a release was recent, *Rollback* ([incident](incident.md)) |
| `alert-<app>-5xx` (mail) | Azure Monitor | more than 10 server errors in 5 minutes | check the logs (below); recent release → *Rollback* |
| `alert-<app>-restarts` (mail) | Azure Monitor | the app keeps crashing and restarting | logs; often a missing setting or a database that cannot be reached |
| Budget 80% / 100% (mail) | Azure or Google budgets | costs this month passed the threshold | look for a preview that was not cleaned up, or traffic that should not be there |
| Dependabot or weekly scan | GitHub | a new known vulnerability in a dependency | merge the update pull request, or open one |

## Where the logs are

- **Azure:** portal → the container app → *Log stream* for now, *Logs* for history (Log Analytics, kept 90 days by
  default). Example query: `ContainerAppConsoleLogs_CL | where TimeGenerated > ago(1h) | order by TimeGenerated desc`.
- **Google Cloud:** console → Cloud Run → the service → *Logs*.
- **VM:** `docker logs <app>-live` on the machine.
