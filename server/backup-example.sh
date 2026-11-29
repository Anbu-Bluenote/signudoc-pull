#!/bin/bash
# Author: Shadow (@anbu-bluenote), built with help from Claude (Anthropic).
# License: MIT, see LICENSE. No warranty.
#
# EXAMPLE nightly backup for a SignuDoc server. Runs on the server, not on the Mac.
# Writes encrypted files that setup-pull.sh can collect:
#   db-YYYYMMDD-HHMMSS.sql.gz.age     database dump
#   files-YYYYMMDD-HHMMSS.tar.gz.age  uploaded files (optional)
# Files are written as *.part first and renamed when complete.
#
# Settings (environment variables):
#   AGE_RECIPIENT  required  public age key (age1...). Keep the private key OFF the server.
#   DB_DUMP_CMD    required  command that writes a database dump to stdout,
#                            e.g. 'pg_dump "$DATABASE_URL"' - adapt it to your setup.
#   BACKUP_DIR     optional  default /opt/signudoc/backups
#   FILES_DIR      optional  folder with uploaded files to include
#   KEEP_DAYS      optional  delete *.age files older than this, default 14
#
# Example cron line (03:15 every night):
#   15 3 * * * AGE_RECIPIENT=age1... DB_DUMP_CMD='pg_dump "$DATABASE_URL"' /opt/signudoc/backup-example.sh
set -euo pipefail
umask 077

: "${AGE_RECIPIENT:?AGE_RECIPIENT (public age key) is required}"
: "${DB_DUMP_CMD:?DB_DUMP_CMD (database dump command) is required}"
BACKUP_DIR="${BACKUP_DIR:-/opt/signudoc/backups}"
FILES_DIR="${FILES_DIR:-}"
KEEP_DAYS="${KEEP_DAYS:-14}"
case "$KEEP_DAYS" in '' | *[!0-9]*)
  echo "KEEP_DAYS must be a number" >&2
  exit 1
  ;;
esac

stamp=$(date +%Y%m%d-%H%M%S)
mkdir -p "$BACKUP_DIR"
DB="$BACKUP_DIR/db-$stamp.sql.gz.age"
FILES="$BACKUP_DIR/files-$stamp.tar.gz.age"
trap 'rm -f "$DB.part" "$FILES.part"' EXIT

bash -c "$DB_DUMP_CMD" | gzip | age -r "$AGE_RECIPIENT" >"$DB.part"
mv "$DB.part" "$DB"

if [ -n "$FILES_DIR" ]; then
  [ -d "$FILES_DIR" ] || {
    echo "FILES_DIR not found: $FILES_DIR" >&2
    exit 1
  }
  tar -C "$FILES_DIR" -czf - . | age -r "$AGE_RECIPIENT" >"$FILES.part"
  mv "$FILES.part" "$FILES"
fi

find "$BACKUP_DIR" -maxdepth 1 -type f -name '*.age' -mtime +"$KEEP_DAYS" -exec rm -f {} +
echo "Backup ok: $DB"
