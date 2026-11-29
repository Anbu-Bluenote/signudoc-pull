#!/bin/bash
# Author: Shadow (@anbu-bluenote), built with help from Claude (Anthropic).
# License: MIT, see LICENSE. No warranty.
# Wraps the SignuDoc pull in its own small app, so only this app
# gets permission for Proton Drive (not bash in general).
set -euo pipefail
APPDIR="$HOME/.local/share/signudoc"
APP="$HOME/Applications/SignuDoc Sync.app"
LABEL="com.example.signudoc-app"
AGENTS="$HOME/Library/LaunchAgents"
PLIST="$AGENTS/$LABEL.plist"
LOG="$HOME/Library/Logs/signudoc-pull.log"
BLOG="$HOME/Library/Logs/signudoc-backup.log"
stop() { echo "ABORT: $*" >&2; exit 1; }
[ "$(uname)" = "Darwin" ] || stop "Please run this on the Mac."
if [ ! -f "$APPDIR/pull-contracts.sh" ] || [ ! -f "$APPDIR/pull-backups.sh" ]; then
  stop "Run setup-pull.sh first."
fi

echo "1/3 Build the app"
mkdir -p "$HOME/Applications"
if [ ! -d "$APP" ]; then
  # $HOME must only expand when the app runs.
  # shellcheck disable=SC2016
  osacompile -o "$APP" \
    -e 'do shell script "/bin/bash \"$HOME/.local/share/signudoc/pull-contracts.sh\" >> \"$HOME/Library/Logs/signudoc-pull.log\" 2>&1 || true"' \
    -e 'do shell script "/bin/bash \"$HOME/.local/share/signudoc/pull-backups.sh\" >> \"$HOME/Library/Logs/signudoc-backup.log\" 2>&1 || true"'
  I="$APP/Contents/Info.plist"
  plutil -replace LSUIElement -bool true "$I"
  plutil -replace CFBundleIdentifier -string com.example.signudoc-sync-app "$I"
  plutil -replace NSFileProviderDomainUsageDescription -string "Saves contracts and encrypted backups to Proton Drive." "$I"
  codesign --force --sign - "$APP"
fi

echo "2/3 Stop old background jobs (moved aside, not deleted)"
mkdir -p "$APPDIR/old"
for old in com.example.signudoc-pull com.example.signudoc-backup; do
  launchctl bootout "gui/$(id -u)/$old" 2>/dev/null || true
  [ -f "$AGENTS/$old.plist" ] && mv "$AGENTS/$old.plist" "$APPDIR/old/"
done

echo "3/3 Start the new job"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-g</string><string>$APP</string></array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>300</integer>
</dict></plist>
EOF
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$APPDIR/backup-zuletzt-ok"
: > "$LOG"; : > "$BLOG"
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo
echo ">>> If a dialog about 'SignuDoc Sync' and Proton Drive appears: ALLOW it."
read -r -p ">>> Then wait 30 seconds and press Enter. " _
echo "--- Contracts:"; tail -n 5 "$LOG"
echo "--- Backups:";   tail -n 5 "$BLOG"
