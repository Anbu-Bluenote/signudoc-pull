#!/bin/bash
# Author: Shadow (@anbu-bluenote), built with help from Claude (Anthropic).
# License: MIT, see LICENSE. No warranty.
#
# Pulls new encrypted backups (*.age) from the SignuDoc server.
# Existing files are never overwritten or deleted.
# Runs hourly, but pulls at most every 6 hours unless "now" is given.
# Installed by setup-pull.sh to ~/.local/share/signudoc/.
# Usage: pull-backups.sh [now] [--dry-run]
set -euo pipefail
umask 077

APPDIR="${SIGNUDOC_APPDIR:-$HOME/.local/share/signudoc}"
# shellcheck source=/dev/null
. "$APPDIR/settings.sh"
# shellcheck source=lib/ssh-pq.sh
. "$APPDIR/ssh-pq.sh"

log() { echo "$(date '+%F %T') $*"; }
warn() {
  log "WARNING: $1"
  osascript -e "display notification \"$1\" with title \"SignuDoc Backup\"" >/dev/null 2>&1 || true
}

FORCE=0
DRY_RUN=0
for arg in "$@"; do
  case "$arg" in
    now) FORCE=1 ;;
    --dry-run)
      DRY_RUN=1
      FORCE=1
      ;;
    *)
      echo "Usage: pull-backups.sh [now] [--dry-run]" >&2
      exit 2
      ;;
  esac
done

MARK="$APPDIR/backup-last-ok"
if [ "$FORCE" = 0 ] && [ -n "$(find "$MARK" -mmin -360 2>/dev/null)" ]; then
  exit 0
fi

TMP=$(mktemp -d)
on_exit() {
  local rc=$?
  rm -rf "$TMP"
  [ "$rc" -eq 0 ] || warn "Backup pull failed"
}
trap on_exit EXIT

# Post-quantum key exchange, see ssh-pq.sh.
PQ_OPT="$(ssh_pq_opt)" || exit 1
# The server only allows this key to run one read-only tar command.
ssh ${PQ_OPT:+"$PQ_OPT"} -i "$BACKUP_KEY" -T -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes \
  -o ConnectTimeout=20 "$SERVER" >"$TMP/backups.tar"
mkdir "$TMP/data"
# tar refuses absolute paths and ".." entries by default.
tar -xf "$TMP/backups.tar" -C "$TMP/data"

[ -d "$PROTON" ] || {
  log "ERROR: Proton Drive folder missing: $PROTON"
  exit 1
}

for target in "$LOCAL_BACKUPS" "$PROTON/$PROTON_BACKUPS"; do
  if [ "$DRY_RUN" = 1 ]; then
    log "Dry run - would copy to $target:"
    rsync -rtnv --ignore-existing --include='*.age' --exclude='*' "$TMP/data/" "$target/"
  else
    mkdir -p "$target"
    rsync -rt --ignore-existing --include='*.age' --exclude='*' "$TMP/data/" "$target/"
  fi
done

if [ -z "$(find "$TMP/data" -name 'db-*.age' -mtime -2)" ]; then
  warn "No database backup from the last 2 days"
fi

if [ "$DRY_RUN" = 1 ]; then
  log "Dry run finished. Nothing was copied."
else
  touch "$MARK"
  log "Backup pull ok"
fi
