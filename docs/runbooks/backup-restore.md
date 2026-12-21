# Backups and the restore drill

A backup you never restored is a hope, not a backup. This page says what to back up, and how to prove every quarter
that you can get it back.

## What to back up

| What | Where it lives | Backed up by | Note |
|---|---|---|---|
| Code, pipeline, infrastructure files | GitHub | GitHub, plus every clone | nothing to do |
| The app's database | the database service | the service's automatic backups | turn on point-in-time restore; keep at least 14 days |
| Uploaded files | blob storage / bucket | soft delete and versioning on the storage | turn both on |
| Secrets | the vault (Key Vault, Secret Manager) | soft delete and purge protection | the values, not only the names |
| Configuration | GitHub variables and environments | `infra/` scripts or files can recreate them | keep the scripts current |

Container images are not backed up: any release can be rebuilt from its `release-<n>` tag.

## The restore drill (every quarter)

The *Restore drill* workflow opens an issue every quarter with this checklist. Do it in a **separate** resource group or
project, never over production.

1. Restore the database to a new server or database, from a point yesterday.
2. Start the app's previous release against the restored copy (a preview, or a temporary app) and open it.
3. Check three things a user would notice: a recent record exists, a count matches production roughly, an uploaded file
   opens.
4. Write down how long it took, from start to working app. That is your real recovery time.
5. Delete the restored copy. Close the issue with the time and anything that went wrong.

## Per provider

| Provider | Database backups | Files |
|---|---|---|
| Azure | Azure SQL and PostgreSQL Flexible Server: automatic, point-in-time restore (set retention to 14–35 days) | Storage account: soft delete for blobs and containers, versioning |
| Google Cloud | Cloud SQL: automated backups and point-in-time recovery | Cloud Storage: object versioning, soft delete |
| VM with Docker | not automatic: schedule `pg_dump` or equivalent to off-site storage, and test it | copy the volume off the machine |
| VM with a tunnel (`vm-docker-tunnel`) | nightly `pg_dump` of every database, 14 days on the server, encrypted off-site with restic (`paved-road-backup`); the quarterly drill restores the latest snapshot for real when `RESTORE_DRILL_DATABASES` is set | the same restic repository; restore by hand with `paved-road-restore-drill` as a model |
