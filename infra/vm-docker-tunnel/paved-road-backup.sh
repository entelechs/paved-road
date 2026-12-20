#!/usr/bin/env bash
# Nightly (paved-road-backup.timer): every database to /var/backups/paved-road (14 days), then encrypted off the
# server with restic when /etc/paved-road/restic.env exists. Previews (<app>_pr_<n>) are not backed up.
set -euo pipefail
E=/etc/paved-road
# shellcheck disable=SC2034 # read by paved-road-restic
PG_CONTAINER=paved-road-postgres BACKUP_DIR=/var/backups/paved-road KEEP_DAYS=14 RESTIC_IMAGE=restic/restic:0.18.1
# shellcheck source=/dev/null
[ ! -f "$E/paved-road.conf" ] || . "$E/paved-road.conf"
# shellcheck source=paved-road-restic.sh
. /usr/local/sbin/paved-road-restic
umask 077; mkdir -p "$BACKUP_DIR"
for d in $(docker exec "$PG_CONTAINER" psql -U postgres -qtA -c \
    "SELECT datname FROM pg_database WHERE NOT datistemplate AND datname <> 'postgres' AND datname !~ '_pr_[0-9]+$'"); do
  f="$BACKUP_DIR/$d-$(date +%Y%m%d).dump"
  docker exec "$PG_CONTAINER" pg_dump -U postgres -Fc "$d" > "$f.tmp" && mv "$f.tmp" "$f" && echo "backup $f"
done
find "$BACKUP_DIR" -name '*.dump' -mtime +"$KEEP_DAYS" -delete
if [ -f "$E/restic.env" ]; then
  restic_ cat config >/dev/null 2>&1 || restic_ init
  restic_ backup --tag nightly "$BACKUP_DIR"
  restic_ forget --prune --keep-daily 14 --keep-weekly 8 --keep-monthly 12
  echo "offsite ok $(date -Is)"
fi
