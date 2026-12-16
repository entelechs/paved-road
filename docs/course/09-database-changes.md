# 9. Database changes that never break a rollback

**Tag:** v0.6.0 · **Files:** `.github/guardrails/migrations.mjs`, `.github/workflows/db-guard.yml`,
`docs/runbooks/database-changes.md`

## Why code rolls back easily and data does not

Lesson 4 showed rollback: the previous version goes live again in seconds. That works for code, because the old image
still exists. The database does **not** go back. If release 8 renamed a column, release 7 crashes the moment it is put
back, and the safe button stops being safe.

```mermaid
flowchart LR
  subgraph Bad [One step: rollback breaks]
    A1[release-7 reads price] --> A2[release-8 renames price → price_eur]
    A2 -->|rollback| A3[release-7 reads price ❌ gone]
  end
  subgraph Good [Expand, then contract: rollback works]
    B1[release-7 reads price] --> B2[release-8 adds price_eur,<br/>writes both]
    B2 -->|rollback| B3[release-7 reads price ✅]
    B2 --> B4[release-10 drops price<br/>label db-contract]
  end
```

## The rule

Every migration must work with the previous version of the code. Add first; remove only later, in its own pull
request, once nothing running uses the old shape. The full method, with a table of common changes, is in
`docs/runbooks/database-changes.md`.

## The check

```mermaid
flowchart TD
  P[Pull request] --> M{Changes a<br/>migration file?}
  M -->|no| OK[Pass]
  M -->|yes| D{Drop, rename, type change,<br/>NOT NULL or truncate?}
  D -->|no, only adds| OK
  D -->|yes| L{Label<br/>db-contract?}
  L -->|no| F[Fail: split into expand<br/>and contract]
  L -->|yes| R[Pass; reviewer confirms nothing<br/>running uses the old shape]
```

It reads only the lines a pull request adds to migration files, so comments and older migrations do not count. It
knows plain SQL, EF Core, Django, Rails and Alembic. Run it locally: `BASE_REF=main node .github/guardrails/migrations.mjs`.

## Exercises

1. Write a migration that renames `customers.phone` to `customers.phone_number`. Open a pull request: what does the
   check say? Now split it into expand and contract pull requests.
2. Add the label `db-contract` to the original pull request. Why does the check pass, and what is the reviewer now
   responsible for?
3. Release 8 adds a nullable column and release 9 makes it required. Roll back from 9 to 8. Does it work? From 9 to 7?
