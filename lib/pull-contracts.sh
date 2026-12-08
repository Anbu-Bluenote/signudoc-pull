#!/bin/bash
# Author: Shadow (@anbu-bluenote), built with help from Claude (Anthropic).
# License: MIT, see LICENSE. No warranty.
#
# Pulls the contract export from the SignuDoc server.
# Copies new and changed files only. Never deletes anything.
# Installed by setup-pull.sh to ~/.local/share/signudoc/.
# Usage: pull-contracts.sh [--dry-run]
set -euo pipefail
umask 077

APPDIR="${SIGNUDOC_APPDIR:-$HOME/.local/share/signudoc}"
# shellcheck source=/dev/null
. "$APPDIR/settings.sh"
# shellcheck source=lib/ssh-pq.sh
. "$APPDIR/ssh-pq.sh"

log() { echo "$(date '+%F %T') $*"; }

DRY_RUN=0
case "${1:-}" in
  --dry-run) DRY_RUN=1 ;;
  "") ;;
  *)
    echo "Usage: pull-contracts.sh [--dry-run]" >&2
    exit 2
    ;;
esac

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Post-quantum key exchange, see ssh-pq.sh.
PQ_OPT="$(ssh_pq_opt)" || exit 1
# The server only allows this key to run one read-only tar command.
ssh ${PQ_OPT:+"$PQ_OPT"} -i "$PULL_KEY" -T -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes \
  -o ConnectTimeout=20 "$SERVER" >"$TMP/export.tgz"
mkdir "$TMP/data"
# tar refuses absolute paths and ".." entries by default.
tar -xzf "$TMP/export.tgz" -C "$TMP/data"

[ -d "$PROTON" ] || {
  log "ERROR: Proton Drive folder missing: $PROTON"
  exit 1
}

for target in "$LOCAL_CONTRACTS" "$PROTON/$PROTON_CONTRACTS"; do
  if [ "$DRY_RUN" = 1 ]; then
    log "Dry run - would copy to $target:"
    rsync -rtcnv "$TMP/data/" "$target/"
  else
    mkdir -p "$target"
    rsync -rtc "$TMP/data/" "$target/"
  fi
done

if [ "$DRY_RUN" = 1 ]; then
  log "Dry run finished. Nothing was copied."
else
  log "Contracts pull ok"
fi
