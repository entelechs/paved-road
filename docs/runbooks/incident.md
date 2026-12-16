# Incident procedure

One page. Print it, or keep it open. An incident is anything that makes the app unusable, wrong, or unsafe for its
users: errors, wrong prices or data, a leak, or a security report.

```mermaid
flowchart TD
  A[Alert, user report or<br/>security report] --> B[1. Open an incident issue<br/>name one lead]
  B --> C{Started after<br/>the last release?}
  C -->|yes or unsure| D[2. Rollback button<br/>previous version live in seconds]
  C -->|no| E[2. Contain: switch the feature off,<br/>block the abuse, scale up]
  D & E --> F[3. Tell the people affected<br/>what, since when, next update at]
  F --> G[4. Fix through a normal pull request<br/>revert or fix, checks, review, release]
  G --> H[5. Close with a short review<br/>within 5 working days]
```

## Severity

| Level | Means | Response |
|---|---|---|
| 1 | down for everyone, data wrong or leaked, security breach | now, also outside office hours; inform management |
| 2 | broken for some users or one important function | within working hours, same day |
| 3 | annoying, with a workaround | normal pull request |

## Steps

1. **Open an issue** with the *Incident* template. The lead decides; others help. Write in the issue as you go: it is
   the timeline afterwards.
2. **Stop the damage first, investigate later.** If it might be the last release: run *Rollback* (no input = the
   previous version). It takes seconds and is safe. Otherwise contain it (switch the feature off, block the abuser).
3. **Communicate** to the people affected: what is wrong, since when, what they can do, when the next update comes.
4. **Fix** through the normal route: a `git revert` or a fix on a branch, pull request, checks, review, release. No
   changes directly in the cloud console; if you had to, write down exactly what, and bring the code in line after.
5. **Review** within five working days, without blame: what happened, why our checks did not catch it, and one or two
   changes so it cannot happen the same way again. Add them as issues.

## Data leaks and personal data

If personal data may have leaked, tell the privacy officer **at once**. Under the GDPR (AVG) a notifiable breach must
be reported to the Autoriteit Persoonsgegevens within 72 hours of discovering it. Do not delete logs: they are
evidence.

## Contacts

| Role | Name | Phone |
|---|---|---|
| Incident lead (first) | | |
| Incident lead (backup) | | |
| Privacy officer | | |
| Hosting account owner | | |
