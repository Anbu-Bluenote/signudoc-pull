#!/bin/bash
# Author: Shadow (@anbu-bluenote), built with help from Claude (Anthropic).
# License: MIT, see LICENSE. No warranty.
# SignuDoc: set up pulling signed contracts AND encrypted server backups
# to the Mac and Proton Drive.
# Run once in the Mac Terminal. Safe to run again.
set -euo pipefail

CONFIG="$(cd "$(dirname "$0")" && pwd)/config.sh"
[ -f "$CONFIG" ] || { echo "ABORT: config.sh is missing (template: config.example.sh)" >&2; exit 1; }
# shellcheck source=/dev/null
. "$CONFIG"
: "${SERVER:?}" "${ADMIN_KEY:?}" "${PROTON:?}"

PULL_KEY="$HOME/.ssh/signudoc_pull"
APPDIR="$HOME/.local/share/signudoc"
PULL="$APPDIR/pull-contracts.sh"
LABEL="com.example.signudoc-pull"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/signudoc-pull.log"
BKEY="$HOME/.ssh/signudoc_backup"
BPULL="$APPDIR/pull-backups.sh"
BLABEL="com.example.signudoc-backup"
BPLIST="$HOME/Library/LaunchAgents/$BLABEL.plist"
BLOG="$HOME/Library/Logs/signudoc-backup.log"

stop() { echo "ABORT: $*" >&2; exit 1; }

[ "$(uname)" = "Darwin" ] || stop "Please run this on the Mac, not on the server."
[ -f "$ADMIN_KEY" ] || stop "SSH key $ADMIN_KEY not found."
[ -d "$PROTON" ] || stop "Proton Drive folder not found: $PROTON"

echo "1/4 Create two pull keys (no passphrase, read-only)"
[ -f "$PULL_KEY" ] || ssh-keygen -q -t ed25519 -N "" -C signudoc-pull -f "$PULL_KEY"
[ -f "$BKEY" ] || ssh-keygen -q -t ed25519 -N "" -C signudoc-backup -f "$BKEY"

echo "2/4 Register them on the server - enter the admin key passphrase now"
LINE1="restrict,command=\"tar -C /opt/signudoc/export -czf - .\" $(cat "$PULL_KEY.pub")"
LINE2="restrict,command=\"tar -C /opt/signudoc/backups --exclude=*.part -cf - .\" $(cat "$BKEY.pub")"
printf '%s\n' "$LINE1" "$LINE2" | ssh -i "$ADMIN_KEY" "$SERVER" '
  set -e
  f=$HOME/.ssh/authorized_keys
  test -d /opt/signudoc/export
  test -d /opt/signudoc/backups
  cp -p "$f" "$f.bak-$(date +%F-%H%M%S)"
  while read -r line; do
    grep -qxF -- "$line" "$f" || printf "\n%s\n" "$line" >> "$f"
  done
' || stop "Could not register the keys on the server."

echo "3/4 Create pull scripts and background jobs"
mkdir -p "$APPDIR" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cat > "$PULL" <<EOF
#!/bin/bash
set -euo pipefail
umask 077
LOCAL="\$HOME/SignuDoc-Contracts"
PROTON="$PROTON"
TMP=\$(mktemp -d)
trap 'rm -rf "\$TMP"' EXIT
ssh -i "$PULL_KEY" -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes -o ConnectTimeout=20 $SERVER > "\$TMP/export.tgz"
mkdir "\$TMP/data"
tar -xzf "\$TMP/export.tgz" -C "\$TMP/data"
[ -d "\$PROTON" ] || { echo "\$(date '+%F %T') ERROR: Proton folder missing"; exit 1; }
for ZIEL in "\$LOCAL" "\$PROTON/SignuDoc-Contracts"; do
  mkdir -p "\$ZIEL"
  # copies only new/changed files, never deletes anything
  rsync -rtc "\$TMP/data/" "\$ZIEL/"
done
echo "\$(date '+%F %T') Contracts pull ok"
EOF
chmod 700 "$PULL"

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$PULL</string></array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>300</integer>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
EOF

cat > "$BPULL" <<EOF
#!/bin/bash
set -euo pipefail
umask 077
LOCAL="\$HOME/SignuDoc-Backups"
PROTON="$PROTON"
MARK="$APPDIR/backup-zuletzt-ok"
# runs hourly but pulls at most every 6 hours ("now" forces it)
if [ "\${1:-}" != "now" ] && [ -n "\$(find "\$MARK" -mmin -360 2>/dev/null)" ]; then exit 0; fi
warn() { echo "\$(date '+%F %T') WARNUNG: \$1"; osascript -e "display notification \"\$1\" with title \"SignuDoc Backup\"" >/dev/null 2>&1 || true; }
trap 'rc=\$?; rm -rf "\${TMP:-}"; [ \$rc -eq 0 ] || warn "Pull failed"' EXIT
TMP=\$(mktemp -d)
ssh -i "$BKEY" -o IdentitiesOnly=yes -o IdentityAgent=none -o BatchMode=yes -o ConnectTimeout=20 $SERVER > "\$TMP/backups.tar"
mkdir "\$TMP/data"
tar -xf "\$TMP/backups.tar" -C "\$TMP/data"
[ -d "\$PROTON" ] || { echo "Proton folder missing"; exit 1; }
for ZIEL in "\$LOCAL" "\$PROTON/SignuDoc-Backups"; do
  mkdir -p "\$ZIEL"
  # only new encrypted files; nothing is overwritten or deleted
  rsync -rt --ignore-existing --include='*.age' --exclude='*' "\$TMP/data/" "\$ZIEL/"
done
touch "\$MARK"
if [ -z "\$(find "\$TMP/data" -name 'db-*.age' -mtime -2)" ]; then warn "No server backup from the last 2 days"; fi
echo "\$(date '+%F %T') Backup pull ok"
EOF
chmod 700 "$BPULL"

sed -e "s#$LABEL#$BLABEL#" -e "s#$PULL#$BPULL#" -e "s#$LOG#$BLOG#" -e "s#<integer>300</integer>#<integer>3600</integer>#" "$PLIST" > "$BPLIST"

echo "4/4 Test run, then start the automation"
/bin/bash "$PULL" || stop "Contracts test run failed - see output above."
/bin/bash "$BPULL" now || stop "Backups test run failed - see output above."
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
: > "$LOG"
launchctl bootstrap "gui/$(id -u)" "$PLIST"
launchctl bootout "gui/$(id -u)/$BLABEL" 2>/dev/null || true
rm -f "$APPDIR/backup-zuletzt-ok"
: > "$BLOG"
launchctl bootstrap "gui/$(id -u)" "$BPLIST"
sleep 20
echo "--- Automation log:"; cat "$LOG"
echo "--- Files in Proton Drive:"; ls "$PROTON/SignuDoc-Contracts"
echo "--- Backup automation log:"; cat "$BLOG"
echo "--- Backups in Proton Drive:"; ls -l "$PROTON/SignuDoc-Backups"
echo "DONE."
