# Database changes: expand, then contract

During a release the new and the previous version run side by side for a moment, and a rollback puts the previous
version back on the **same** database. So every migration must work with both versions. In practice:

1. **Expand** (one pull request, released): only add. New columns are nullable or have a default; new tables; new
   indexes. The code writes to both old and new, reads the old.
2. **Migrate** (one or more pull requests): copy existing data into the new shape in small batches; switch reading to
   the new shape. Still writing both.
3. **Contract** (a later pull request, with the label `db-contract`): once no running version uses the old shape (the
   live one *and* the previous one, which rollback would bring back), stop writing it and drop it.

```mermaid
sequenceDiagram
  participant DB as Database
  participant V1 as release-7 (old code)
  participant V2 as release-8
  participant V3 as release-9
  Note over DB: Expand: ADD COLUMN price_cents NULL
  V1->>DB: reads and writes price (still works)
  V2->>DB: writes price and price_cents, reads price
  Note over DB: Migrate: backfill price_cents
  V3->>DB: writes both, reads price_cents
  Note over V1,V3: rollback to release-8 or -7 still works
  Note over DB: Contract (release-10, label db-contract): DROP COLUMN price
```

## Common changes

| You want to | Expand step | Contract step (later) |
|---|---|---|
| rename a column | add the new column, write both, backfill, read new | drop the old column |
| make a column required | add it nullable, fill it, make every write set it | `NOT NULL` |
| change a type | add a column with the new type, write both, backfill | drop the old one |
| remove a table | stop using it in the code, release | drop it |

## The check

The *Database changes* workflow reads the added lines of migration files (SQL, EF Core, Django, Rails, Alembic) and
fails on drop, rename, type changes, `NOT NULL` and truncate. With the label `db-contract` it passes; the reviewer then
confirms that no running version still needs what is removed.

## Before a contract step

- [ ] The expand step is released, and at least one more release came after it (so rollback lands on a version that
      no longer uses the old shape).
- [ ] The database backup from just before the release exists (see [backup-restore.md](backup-restore.md)).
- [ ] Data in the old shape is copied, and the count matches.
