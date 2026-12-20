# shellcheck shell=bash
# restic in a container, with the repository settings and the SSH key of /etc/paved-road (root-only, mode 600).
# Sourced by paved-road-backup and paved-road-restore-drill.
#   RESTIC_REPOSITORY=sftp:u123456@u123456.your-storagebox.de:paved-road   (a RELATIVE path on a Hetzner Storage Box)
# The SSH folder is mounted read-only, so its config says UpdateHostKeys no (bootstrap.sh writes it).
restic_() {
  docker run --rm -i --hostname paved-road --env-file /etc/paved-road/restic.env \
    -v /etc/paved-road/restic-ssh:/root/.ssh:ro -v paved-road-restic-cache:/root/.cache/restic \
    -v "${BACKUP_DIR:-/var/backups/paved-road}:${BACKUP_DIR:-/var/backups/paved-road}:ro" \
    ${RESTIC_EXTRA[@]+"${RESTIC_EXTRA[@]}"} "${RESTIC_IMAGE:-restic/restic:0.18.1}" "$@"
}
