#!/usr/bin/env bash
# The quarterly restore drill, for real: the latest off-site snapshot of DATABASE, restored into a scratch database
# next to production, with row counts per table. Root-owned; the deploy user may start it with sudo, so GitHub never
# holds the restic password.   paved-road-restore-drill <database>
set -euo pipefail
E=/etc/paved-road
# shellcheck disable=SC2034 # read by paved-road-restic
PG_CONTAINER=paved-road-postgres BACKUP_DIR=/var/backups/paved-road RESTIC_IMAGE=restic/restic:0.18.1
# shellcheck source=/dev/null
[ ! -f "$E/paved-road.conf" ] || . "$E/paved-road.conf"
db=${1:-}; [[ "$db" =~ ^[a-z0-9_]{1,40}$ ]] || { echo "usage: paved-road-restore-drill <database>" >&2; exit 2; }
[ -f "$E/restic.env" ] || { echo "No $E/restic.env: off-site backups are not set up on this server." >&2; exit 1; }
start=$(date +%s); scratch=$(mktemp -d /var/tmp/drill.XXXXXX); drill="drill_$db"
cleanup() {
  docker exec "$PG_CONTAINER" dropdb -U postgres --if-exists --force "$drill" >/dev/null 2>&1 || true
  case "$scratch" in /var/tmp/drill.*) find "$scratch" -delete ;; esac
}
trap cleanup EXIT
# shellcheck disable=SC2034 # read by paved-road-restic
RESTIC_EXTRA=(-v "$scratch:/restore")
# shellcheck source=paved-road-restic.sh
. /usr/local/sbin/paved-road-restic
echo "### Restore drill: $db"
echo "Snapshot: $(restic_ snapshots latest --compact | grep -E '^[0-9a-f]{8} ' | tail -1)"
restic_ restore latest --target /restore --include "$BACKUP_DIR/$db-*.dump" >/dev/null
f=$(find "$scratch" -name "$db-*.dump" | sort | tail -1)
[ -n "$f" ] || { echo "The latest snapshot has no dump of $db." >&2; exit 1; }
echo "Dump: $(basename "$f"), $(du -h "$f" | cut -f1)"
docker exec "$PG_CONTAINER" createdb -U postgres "$drill"
docker exec -i "$PG_CONTAINER" pg_restore -U postgres --no-owner --no-acl -d "$drill" < "$f"
echo; echo "| Table | Rows |"; echo "|---|---:|"
docker exec "$PG_CONTAINER" psql -U postgres -d "$drill" -qtA -F ' | ' -c "
  SELECT table_schema || '.' || table_name,
         (xpath('/row/c/text()', query_to_xml(format('SELECT count(*) AS c FROM %I.%I', table_schema, table_name), false, true, '')))[1]::text
  FROM information_schema.tables
  WHERE table_type = 'BASE TABLE' AND table_schema NOT IN ('pg_catalog', 'information_schema')
  ORDER BY 1" | sed 's/^/| /; s/$/ |/'
echo; echo "Restored and counted in $(( $(date +%s) - start )) seconds; the scratch database is dropped again."
