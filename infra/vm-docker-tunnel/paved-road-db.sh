#!/usr/bin/env bash
# Databases in the shared Postgres, without giving GitHub its superuser password. Root-owned; the user deploy may run
# only the preview commands through sudo (bootstrap.sh). Talks to Postgres over its local socket (docker exec).
#
#   paved-road-db app-create <app>             role and database <app> (dashes become _); DATABASE_URL into <app>.env
#   paved-road-db preview-create <app> <pr>    role and database <app>_pr_<pr>; DATABASE_URL into <app>.pr-<pr>.env
#   paved-road-db preview-drop <app> <pr>      drop them again (fine if already gone)
set -euo pipefail
E=/etc/paved-road
PG_CONTAINER=paved-road-postgres PG_HOST=paved-road-postgres
# shellcheck source=/dev/null
[ ! -f "$E/paved-road.conf" ] || . "$E/paved-road.conf"
die() { echo "paved-road-db: $*" >&2; exit 1; }
psql_() { docker exec -i "$PG_CONTAINER" psql -v ON_ERROR_STOP=1 -U postgres -qtA "$@"; }
# (-i is for the heredocs below; callers over ssh pass </dev/null so a -c query cannot eat their script)
app=${2:-}; [[ "$app" =~ ^[a-z][a-z0-9-]{0,29}$ ]] || die "app name: lowercase letters, digits and dashes"
base=${app//-/_}
docker inspect "$PG_CONTAINER" >/dev/null 2>&1 || die "no Postgres container $PG_CONTAINER (POSTGRES=yes in bootstrap.sh, or PG_CONTAINER in $E/paved-road.conf)"

# make NAME ENVFILE: role NAME owning database NAME; the password only in ENVFILE (root:deploy 640)
make() {
  local name=$1 file=$2 pass
  if [ -n "$(psql_ -c "SELECT 1 FROM pg_database WHERE datname = '$name'")" ] && grep -q "@$PG_HOST:5432/$name\$" "$file" 2>/dev/null; then
    echo "database $name exists"; return 0
  fi
  pass=$(openssl rand -hex 24)
  psql_ -v name="$name" -v pass="$pass" <<'SQL'
SELECT format('CREATE ROLE %I LOGIN PASSWORD %L', :'name', :'pass') WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'name') \gexec
SELECT format('ALTER ROLE %I PASSWORD %L', :'name', :'pass') \gexec
SELECT format('CREATE DATABASE %I OWNER %I', :'name', :'name') WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'name') \gexec
SELECT format('REVOKE ALL ON DATABASE %I FROM PUBLIC', :'name') \gexec
SQL
  touch "$file"; chown root:deploy "$file"; chmod 640 "$file"
  local next; next=$(grep -v '^DATABASE_URL=' "$file" || true)
  printf '%s\nDATABASE_URL=postgres://%s:%s@%s:5432/%s\n' "$next" "$name" "$pass" "$PG_HOST" "$name" | sed '/^$/d' > "$file.next"
  cat "$file.next" > "$file"   # `cat >` keeps owner and mode
  : > "$file.next"; unlink "$file.next"
  echo "database $name ready"
}

case "${1:-}" in
  app-create) make "$base" "$E/$app.env" ;;
  preview-create|preview-drop)
    pr=${3:-}; [[ "$pr" =~ ^[0-9]{1,7}$ ]] || die "pull request number expected"
    name="${base}_pr_$pr"
    if [ "$1" = preview-create ]; then make "$name" "$E/$app.pr-$pr.env"
    else
      psql_ -v name="$name" <<'SQL'
SELECT format('DROP DATABASE IF EXISTS %I WITH (FORCE)', :'name') \gexec
SELECT format('DROP ROLE IF EXISTS %I', :'name') \gexec
SQL
      [ ! -e "$E/$app.pr-$pr.env" ] || unlink "$E/$app.pr-$pr.env"
      echo "database $name dropped"
    fi ;;
  *) die "usage: paved-road-db app-create <app> | preview-create <app> <pr> | preview-drop <app> <pr>" ;;
esac
