#!/bin/bash
# Author: Shadow (@anbu-bluenote), built with help from Claude (Anthropic).
# License: MIT, see LICENSE. No warranty.
#
# Sets up pulling signed contracts and encrypted backups from a self-hosted
# SignuDoc server to this Mac and Proton Drive.
# Run once in the Mac Terminal. Safe to run again.
# Usage: bash setup-pull.sh [--dry-run]
set -euo pipefail

stop() {
  echo "ABORT: $*" >&2
  exit 1
}

DRY_RUN=0
case "${1:-}" in
  --dry-run) DRY_RUN=1 ;;
  "") ;;
  *)
    echo "Usage: bash setup-pull.sh [--dry-run]" >&2
    exit 2
    ;;
esac

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONFIG="${SIGNUDOC_PULL_CONFIG:-$SCRIPT_DIR/config.sh}"
[ -f "$CONFIG" ] || stop "config.sh is missing (template: config.example.sh)"
# shellcheck source=/dev/null
. "$CONFIG"
: "${SERVER:?SERVER is not set in config.sh}"
: "${ADMIN_KEY:?ADMIN_KEY is not set in config.sh}"
: "${PROTON:?PROTON is not set in config.sh}"
REMOTE_EXPORT="${REMOTE_EXPORT:-/opt/signudoc/export}"
REMOTE_BACKUPS="${REMOTE_BACKUPS:-/opt/signudoc/backups}"
ALLOW_FROM="${ALLOW_FROM:-}"
LOCAL_CONTRACTS="${LOCAL_CONTRACTS:-$HOME/SignuDoc-Contracts}"
LOCAL_BACKUPS="${LOCAL_BACKUPS:-$HOME/SignuDoc-Backups}"
PROTON_CONTRACTS="${PROTON_CONTRACTS:-SignuDoc-Contracts}"
PROTON_BACKUPS="${PROTON_BACKUPS:-SignuDoc-Backups}"
LABEL_PREFIX="${LABEL_PREFIX:-com.example}"
SSH_PQ="${SSH_PQ:-prefer}"

# These values end up in server-side key restrictions: allow only safe characters.
case "$SERVER" in *[!A-Za-z0-9_.@:-]*) stop "SERVER contains invalid characters." ;; esac
case "$REMOTE_EXPORT$REMOTE_BACKUPS" in
  *[!A-Za-z0-9_./-]*) stop "REMOTE_EXPORT and REMOTE_BACKUPS may only use letters, digits and _ . / -" ;;
esac
case "$ALLOW_FROM" in *[!A-Za-z0-9_.:/,*?-]*) stop "ALLOW_FROM contains invalid characters." ;; esac
case "$LABEL_PREFIX" in *[!A-Za-z0-9.-]*) stop "LABEL_PREFIX contains invalid characters." ;; esac
case "$PROTON_CONTRACTS$PROTON_BACKUPS" in */* | "") stop "PROTON_CONTRACTS and PROTON_BACKUPS must be plain folder names." ;; esac
case "$SSH_PQ" in prefer | require | off) ;; *) stop "SSH_PQ must be prefer, require or off." ;; esac

APPDIR="$HOME/.local/share/signudoc"
PULL_KEY="$HOME/.ssh/signudoc_pull"
BACKUP_KEY="$HOME/.ssh/signudoc_backup"
LABEL="$LABEL_PREFIX.signudoc-pull"
BLABEL="$LABEL_PREFIX.signudoc-backup"
AGENTS="$HOME/Library/LaunchAgents"
LOG="$HOME/Library/Logs/signudoc-pull.log"
BLOG="$HOME/Library/Logs/signudoc-backup.log"

FROM_OPT=""
[ -z "$ALLOW_FROM" ] || FROM_OPT="from=\"$ALLOW_FROM\","
CMD_EXPORT="tar -C $REMOTE_EXPORT -czf - ."
CMD_BACKUPS="tar -C $REMOTE_BACKUPS --exclude=*.part -cf - ."

# One authorized_keys line: restricted to a single read-only command.
key_line() {
  local pub="<new public key>"
  [ ! -f "$2.pub" ] || pub="$(cat "$2.pub")"
  printf 'restrict,%scommand="%s" %s\n' "$FROM_OPT" "$1" "$pub"
}

# Runs on the server via the admin key. Adds the key lines and replaces
# older lines for the same keys, so changed restrictions take effect.
remote_register_script() {
  cat <<'REMOTE'
set -eu
export_dir=$1; backups_dir=$2; shift 2
for d in "$export_dir" "$backups_dir"; do
  [ -d "$d" ] || { echo "Missing on server: $d" >&2; exit 1; }
done
f="$HOME/.ssh/authorized_keys"
mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"; touch "$f"; chmod 600 "$f"
cp -p "$f" "$f.bak-$(date +%Y%m%d-%H%M%S)"
for line in "$@"; do
  blob=$(printf '%s\n' "$line" | awk '{print $(NF-1)}')
  [ -n "$blob" ] || { echo "Invalid key line" >&2; exit 1; }
  grep -vF -- "$blob" "$f" > "$f.new" || true
  printf '%s\n' "$line" >> "$f.new"
  cat "$f.new" > "$f"; rm -f "$f.new"
done
echo "Server: keys registered."
REMOTE
}

write_settings() {
  {
    echo "# Written by setup-pull.sh. Re-run setup-pull.sh to change."
    printf 'SERVER=%q\n' "$SERVER"
    printf 'PROTON=%q\n' "$PROTON"
    printf 'PULL_KEY=%q\n' "$PULL_KEY"
    printf 'BACKUP_KEY=%q\n' "$BACKUP_KEY"
    printf 'LOCAL_CONTRACTS=%q\n' "$LOCAL_CONTRACTS"
    printf 'LOCAL_BACKUPS=%q\n' "$LOCAL_BACKUPS"
    printf 'PROTON_CONTRACTS=%q\n' "$PROTON_CONTRACTS"
    printf 'PROTON_BACKUPS=%q\n' "$PROTON_BACKUPS"
    printf 'LABEL_PREFIX=%q\n' "$LABEL_PREFIX"
    printf 'SSH_PQ=%q\n' "$SSH_PQ"
  } >"$APPDIR/settings.sh"
  chmod 600 "$APPDIR/settings.sh"
}

# write_plist LABEL SCRIPT INTERVAL LOGFILE
write_plist() {
  cat >"$AGENTS/$1.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$1</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$2</string></array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>$3</integer>
  <key>StandardOutPath</key><string>$4</string>
  <key>StandardErrorPath</key><string>$4</string>
</dict></plist>
EOF
}

[ "$(uname)" = "Darwin" ] || stop "Please run this on the Mac, not on the server."
[ -f "$ADMIN_KEY" ] || stop "SSH key $ADMIN_KEY not found."
[ -d "$PROTON" ] || stop "Proton Drive folder not found: $PROTON"
if [ ! -f "$SCRIPT_DIR/lib/pull-contracts.sh" ] || [ ! -f "$SCRIPT_DIR/lib/pull-backups.sh" ] ||
  [ ! -f "$SCRIPT_DIR/lib/ssh-pq.sh" ]; then
  stop "lib/ folder is missing. Run this script from the repository folder."
fi
# shellcheck source=lib/ssh-pq.sh
. "$SCRIPT_DIR/lib/ssh-pq.sh"
PQ_AVAILABLE="$(ssh_pq_available)"
PQ_OPT="$(ssh_pq_opt)" || stop "No post-quantum key exchange in this ssh (SSH_PQ=require)."
if [ -n "$PQ_AVAILABLE" ] && [ "$SSH_PQ" != off ]; then
  PQ_INFO="post-quantum hybrid ($PQ_AVAILABLE), SSH_PQ=$SSH_PQ"
else
  PQ_INFO="classical only, SSH_PQ=$SSH_PQ"
fi

if [ "$DRY_RUN" = 1 ]; then
  echo "DRY RUN - nothing will be changed."
  echo "Config:          $CONFIG"
  echo "Server:          $SERVER"
  echo "Key exchange:    $PQ_INFO"
  echo "Server folders:  $REMOTE_EXPORT (contracts), $REMOTE_BACKUPS (backups)"
  echo "Pull keys:       $PULL_KEY, $BACKUP_KEY (created if missing, no passphrase)"
  echo "Server lines to add to ~/.ssh/authorized_keys:"
  key_line "$CMD_EXPORT" "$PULL_KEY"
  key_line "$CMD_BACKUPS" "$BACKUP_KEY"
  echo "Scripts:         $APPDIR"
  echo "Contracts to:    $LOCAL_CONTRACTS and $PROTON/$PROTON_CONTRACTS"
  echo "Backups to:      $LOCAL_BACKUPS and $PROTON/$PROTON_BACKUPS"
  echo "Background jobs: $LABEL (every 5 min), $BLABEL (hourly, pulls at most every 6 h)"
  echo "DRY RUN finished. Nothing was changed."
  exit 0
fi

echo "1/4 Create two pull keys (no passphrase, read-only)"
mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"
[ -f "$PULL_KEY" ] || ssh-keygen -q -t ed25519 -N "" -C signudoc-pull -f "$PULL_KEY"
[ -f "$BACKUP_KEY" ] || ssh-keygen -q -t ed25519 -N "" -C signudoc-backup -f "$BACKUP_KEY"

echo "2/4 Register them on the server - enter the admin key passphrase if asked"
LINE1="$(key_line "$CMD_EXPORT" "$PULL_KEY")"
LINE2="$(key_line "$CMD_BACKUPS" "$BACKUP_KEY")"
ARGS="$(printf '%q ' "$REMOTE_EXPORT" "$REMOTE_BACKUPS" "$LINE1" "$LINE2")"
remote_register_script | ssh ${PQ_OPT:+"$PQ_OPT"} -i "$ADMIN_KEY" "$SERVER" "bash -s -- $ARGS" ||
  stop "Could not register the keys on the server."

echo "3/4 Install pull scripts and background jobs"
mkdir -p "$APPDIR" "$AGENTS" "$HOME/Library/Logs"
chmod 700 "$APPDIR"
install -m 700 "$SCRIPT_DIR/lib/pull-contracts.sh" "$APPDIR/pull-contracts.sh"
install -m 700 "$SCRIPT_DIR/lib/pull-backups.sh" "$APPDIR/pull-backups.sh"
install -m 600 "$SCRIPT_DIR/lib/ssh-pq.sh" "$APPDIR/ssh-pq.sh"
write_settings
write_plist "$LABEL" "$APPDIR/pull-contracts.sh" 300 "$LOG"
write_plist "$BLABEL" "$APPDIR/pull-backups.sh" 3600 "$BLOG"

echo "4/4 Test run, then start the automation"
/bin/bash "$APPDIR/pull-contracts.sh" || stop "Contracts test run failed - see output above."
/bin/bash "$APPDIR/pull-backups.sh" now || stop "Backups test run failed - see output above."
for job in "$LABEL" "$BLABEL"; do
  launchctl bootout "gui/$(id -u)/$job" 2>/dev/null || true
done
rm -f "$APPDIR/backup-last-ok"
: >"$LOG"
: >"$BLOG"
launchctl bootstrap "gui/$(id -u)" "$AGENTS/$LABEL.plist"
launchctl bootstrap "gui/$(id -u)" "$AGENTS/$BLABEL.plist"
sleep "${SIGNUDOC_PULL_WAIT:-20}"
echo "--- Automation log:"
cat "$LOG"
echo "--- Backup automation log:"
cat "$BLOG"
echo "--- Contracts in Proton Drive:"
ls "$PROTON/$PROTON_CONTRACTS"
echo "--- Backups in Proton Drive:"
ls -l "$PROTON/$PROTON_BACKUPS"
echo "DONE. Next: bash setup-app.sh"
