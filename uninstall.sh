#!/bin/bash
# Author: Shadow (@anbu-bluenote), built with help from Claude (Anthropic).
# License: MIT, see LICENSE. No warranty.
#
# Removes the background jobs, the app and the installed scripts.
# Never touches pulled contracts, backups or logs.
# Usage: bash uninstall.sh [--dry-run] [--remove-server-keys]
#   --remove-server-keys  also removes the two pull keys from the server
#                         (uses ADMIN_KEY from config.sh) and deletes them locally.
set -euo pipefail

stop() {
  echo "ABORT: $*" >&2
  exit 1
}

DRY_RUN=0
REMOVE_KEYS=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    --remove-server-keys) REMOVE_KEYS=1 ;;
    *)
      echo "Usage: bash uninstall.sh [--dry-run] [--remove-server-keys]" >&2
      exit 2
      ;;
  esac
done

[ "$(uname)" = "Darwin" ] || stop "Please run this on the Mac."

APPDIR="$HOME/.local/share/signudoc"
LABEL_PREFIX="com.example"
if [ -f "$APPDIR/settings.sh" ]; then
  # shellcheck source=/dev/null
  . "$APPDIR/settings.sh"
fi
LABEL_PREFIX="${LABEL_PREFIX:-com.example}"
AGENTS="$HOME/Library/LaunchAgents"
APP="$HOME/Applications/SignuDoc Sync.app"
PULL_KEY="$HOME/.ssh/signudoc_pull"
BACKUP_KEY="$HOME/.ssh/signudoc_backup"

run() {
  if [ "$DRY_RUN" = 1 ]; then echo "would run: $*"; else "$@"; fi
}

if [ "$REMOVE_KEYS" = 1 ]; then
  SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
  CONFIG="${SIGNUDOC_PULL_CONFIG:-$SCRIPT_DIR/config.sh}"
  [ -f "$CONFIG" ] || stop "--remove-server-keys needs config.sh with SERVER and ADMIN_KEY."
  # shellcheck source=/dev/null
  . "$CONFIG"
  : "${SERVER:?}" "${ADMIN_KEY:?}"
  # shellcheck source=lib/ssh-pq.sh
  . "$SCRIPT_DIR/lib/ssh-pq.sh"
  PQ_OPT="$(ssh_pq_opt)" || stop "No post-quantum key exchange in this ssh (SSH_PQ=require)."
  BLOBS=""
  for k in "$PULL_KEY" "$BACKUP_KEY"; do
    [ ! -f "$k.pub" ] || BLOBS="$BLOBS $(awk '{print $2}' "$k.pub")"
  done
  if [ -z "$BLOBS" ]; then
    echo "No local pull keys found - nothing to remove on the server."
  elif [ "$DRY_RUN" = 1 ]; then
    echo "would remove 2 pull keys from ~/.ssh/authorized_keys on $SERVER"
  else
    echo "Removing pull keys from the server - enter the admin key passphrase if asked"
    # shellcheck disable=SC2016,SC2086
    ssh ${PQ_OPT:+"$PQ_OPT"} -i "$ADMIN_KEY" "$SERVER" "bash -s -- $BLOBS" <<'REMOTE'
set -eu
f="$HOME/.ssh/authorized_keys"
[ -f "$f" ] || exit 0
cp -p "$f" "$f.bak-$(date +%Y%m%d-%H%M%S)"
for blob in "$@"; do
  grep -vF -- "$blob" "$f" > "$f.new" || true
  cat "$f.new" > "$f"; rm -f "$f.new"
done
echo "Server: pull keys removed."
REMOTE
  fi
fi

for job in "$LABEL_PREFIX.signudoc-app" "$LABEL_PREFIX.signudoc-pull" "$LABEL_PREFIX.signudoc-backup"; do
  if [ "$DRY_RUN" = 1 ]; then
    echo "would stop: $job"
  else
    launchctl bootout "gui/$(id -u)/$job" 2>/dev/null || true
  fi
  [ ! -f "$AGENTS/$job.plist" ] || run rm -f "$AGENTS/$job.plist"
done
[ ! -d "$APP" ] || run rm -rf "$APP"
for f in pull-contracts.sh pull-backups.sh ssh-pq.sh settings.sh backup-last-ok; do
  [ ! -f "$APPDIR/$f" ] || run rm -f "$APPDIR/$f"
done
[ ! -d "$APPDIR/old" ] || run rm -rf "$APPDIR/old"
if [ "$REMOVE_KEYS" = 1 ]; then
  for k in "$PULL_KEY" "$BACKUP_KEY"; do
    [ ! -f "$k" ] || run rm -f "$k" "$k.pub"
  done
fi

if [ "$DRY_RUN" = 1 ]; then
  echo "DRY RUN finished. Nothing was changed."
else
  echo "Uninstalled. Your contracts, backups and logs were not touched."
fi
