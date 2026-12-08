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
#   AGE_RECIPIENT       public age key (age1...), or
#   AGE_RECIPIENT_FILE  file with the public key - easier for long post-quantum keys.
#                       One of the two is required. Keep the private key OFF the server.
#                       Use a post-quantum key (age1pq1..., age 1.3 or newer):
#                       classic X25519 backups could be decrypted by a future quantum computer.
#   DB_DUMP_CMD    required  command that writes a database dump to stdout,
#                            e.g. 'pg_dump "$DATABASE_URL"' - adapt it to your setup.
#   BACKUP_DIR     optional  default /opt/signudoc/backups
#   FILES_DIR      optional  folder with uploaded files to include
#   KEEP_DAYS      optional  delete *.age files older than this, default 14
#
# Example cron line (03:15 every night):
#   15 3 * * * AGE_RECIPIENT_FILE=/opt/signudoc/backup-recipient.txt DB_DUMP_CMD='pg_dump "$DATABASE_URL"' /opt/signudoc/backup-example.sh
set -euo pipefail
umask 077

AGE_RECIPIENT="${AGE_RECIPIENT:-}"
AGE_RECIPIENT_FILE="${AGE_RECIPIENT_FILE:-}"
AGE="${AGE:-age}"
if [ -n "$AGE_RECIPIENT_FILE" ]; then
  [ -f "$AGE_RECIPIENT_FILE" ] || {
    echo "AGE_RECIPIENT_FILE not found: $AGE_RECIPIENT_FILE" >&2
    exit 1
  }
  RECIPIENT_OPT=(-R "$AGE_RECIPIENT_FILE")
  KEY_TEXT="$(cat "$AGE_RECIPIENT_FILE")"
elif [ -n "$AGE_RECIPIENT" ]; then
  RECIPIENT_OPT=(-r "$AGE_RECIPIENT")
  KEY_TEXT="$AGE_RECIPIENT"
else
  echo "AGE_RECIPIENT or AGE_RECIPIENT_FILE (public age key) is required" >&2
  exit 1
fi
case "$KEY_TEXT" in
  *age1pq1*) ;;
  *) echo "WARNING: not a post-quantum key (age1pq1...). See docs/SERVER.md." >&2 ;;
esac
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

bash -c "$DB_DUMP_CMD" | gzip | "$AGE" "${RECIPIENT_OPT[@]}" >"$DB.part"
mv "$DB.part" "$DB"

if [ -n "$FILES_DIR" ]; then
  [ -d "$FILES_DIR" ] || {
    echo "FILES_DIR not found: $FILES_DIR" >&2
    exit 1
  }
  tar -C "$FILES_DIR" -czf - . | "$AGE" "${RECIPIENT_OPT[@]}" >"$FILES.part"
  mv "$FILES.part" "$FILES"
fi

find "$BACKUP_DIR" -maxdepth 1 -type f -name '*.age' -mtime +"$KEEP_DAYS" -exec rm -f {} +
echo "Backup ok: $DB"
