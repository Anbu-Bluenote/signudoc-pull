#!/bin/bash
# Author: Shadow (@anbu-bluenote), built with help from Claude (Anthropic).
# License: MIT, see LICENSE. No warranty.
#
# Wraps the SignuDoc pull in its own small app, so only this app
# gets permission for Proton Drive (not bash in general).
# Run after setup-pull.sh.
set -euo pipefail

stop() {
  echo "ABORT: $*" >&2
  exit 1
}

APPDIR="$HOME/.local/share/signudoc"
[ "$(uname)" = "Darwin" ] || stop "Please run this on the Mac."
if [ ! -f "$APPDIR/pull-contracts.sh" ] || [ ! -f "$APPDIR/pull-backups.sh" ] || [ ! -f "$APPDIR/settings.sh" ]; then
  stop "Run setup-pull.sh first."
fi
# shellcheck source=/dev/null
. "$APPDIR/settings.sh"
LABEL_PREFIX="${LABEL_PREFIX:-com.example}"

APP="$HOME/Applications/SignuDoc Sync.app"
LABEL="$LABEL_PREFIX.signudoc-app"
AGENTS="$HOME/Library/LaunchAgents"
PLIST="$AGENTS/$LABEL.plist"
LOG="$HOME/Library/Logs/signudoc-pull.log"
BLOG="$HOME/Library/Logs/signudoc-backup.log"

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
  plutil -replace CFBundleIdentifier -string "$LABEL_PREFIX.signudoc-sync-app" "$I"
  plutil -replace NSFileProviderDomainUsageDescription -string "Saves contracts and encrypted backups to Proton Drive." "$I"
  codesign --force --sign - "$APP"
fi

echo "2/3 Stop old background jobs (moved aside, not deleted)"
mkdir -p "$APPDIR/old"
for old in "$LABEL_PREFIX.signudoc-pull" "$LABEL_PREFIX.signudoc-backup"; do
  launchctl bootout "gui/$(id -u)/$old" 2>/dev/null || true
  if [ -f "$AGENTS/$old.plist" ]; then
    mv "$AGENTS/$old.plist" "$APPDIR/old/"
  fi
done

echo "3/3 Start the new job"
mkdir -p "$AGENTS" "$HOME/Library/Logs"
cat >"$PLIST" <<EOF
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
rm -f "$APPDIR/backup-last-ok"
: >"$LOG"
: >"$BLOG"
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo
echo ">>> If a dialog about 'SignuDoc Sync' and Proton Drive appears: ALLOW it."
read -r -p ">>> Then wait 30 seconds and press Enter. " _
echo "--- Contracts:"
tail -n 5 "$LOG"
echo "--- Backups:"
tail -n 5 "$BLOG"
