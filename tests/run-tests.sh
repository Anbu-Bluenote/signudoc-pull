#!/bin/bash
# Checks are passed as strings to eval on purpose.
# shellcheck disable=SC2016,SC2034
# Automated tests for signudoc-pull.
# Runs on Linux and macOS. Uses a fake server and fake macOS tools
# (launchctl, osascript, osacompile, plutil, codesign), so nothing on this
# machine or on a real server is changed.
# The fake ssh enforces the server-side key restrictions like a real server.
# Usage: bash tests/run-tests.sh
set -uo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
PASS=0
FAIL=0
ok() {
  PASS=$((PASS + 1))
  echo "  ok   $1"
}
bad() {
  FAIL=$((FAIL + 1))
  echo "  FAIL $1"
}
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

need() { command -v "$1" >/dev/null 2>&1 || {
  echo "missing tool: $1" >&2
  exit 2
}; }
for t in ssh-keygen rsync tar python3 awk; do need "$t"; done

set_age_days() { python3 -c 'import os,sys,time; t=time.time()-float(sys.argv[2])*86400; os.utime(sys.argv[1],(t,t))' "$1" "$2"; }

# ---------- fake tools ----------
make_mocks() {
  local bin="$1"
  mkdir -p "$bin"
  cat >"$bin/uname" <<'EOF'
#!/bin/bash
echo Darwin
EOF
  for t in launchctl osascript plutil codesign open; do
    cat >"$bin/$t" <<EOF
#!/bin/bash
echo "$t \$*" >> "\$MOCK_LOG"
EOF
  done
  cat >"$bin/osacompile" <<'EOF'
#!/bin/bash
echo "osacompile $*" >> "$MOCK_LOG"
while [ $# -gt 0 ]; do
  if [ "$1" = "-o" ]; then mkdir -p "$2/Contents"; echo '<plist/>' > "$2/Contents/Info.plist"; shift 2; else shift; fi
done
EOF
  cat >"$bin/ssh" <<'EOF'
#!/bin/bash
# Fake ssh: admin key = full shell on the fake server,
# other keys = only the forced command from authorized_keys.
# "ssh -Q kex" lists $MOCK_KEX, like a real client lists its algorithms.
if [ "${1:-}" = "-Q" ]; then
  printf '%s\n' ${MOCK_KEX-curve25519-sha256 sntrup761x25519-sha512@openssh.com mlkem768x25519-sha256}
  exit 0
fi
key=""
kex="default"
while [ $# -gt 0 ]; do
  case "$1" in
    -i) key=$2; shift 2 ;;
    -oKexAlgorithms=*) kex=${1#-oKexAlgorithms=}; shift ;;
    -o|-p) shift 2 ;;
    -*) shift ;;
    *) break ;;
  esac
done
host=$1; shift
cmd="$*"
echo "ssh $(basename "$key") $host kex=$kex" >> "$MOCK_LOG"
if [ "$key" = "$MOCK_ADMIN_KEY" ]; then
  HOME="$MOCK_SERVER_HOME" exec bash -c "$cmd"
fi
blob=$(awk '{print $2}' "$key.pub")
line=$(grep -F -- "$blob" "$MOCK_SERVER_HOME/.ssh/authorized_keys" 2>/dev/null | head -n 1)
[ -n "$line" ] || { echo "Permission denied (publickey)." >&2; exit 255; }
case "$line" in restrict,*) ;; *) echo "mock: key line is not restricted" >&2; exit 98 ;; esac
forced=$(printf '%s\n' "$line" | sed -n 's/.*command="\([^"]*\)".*/\1/p')
[ -n "$forced" ] || { echo "mock: no forced command" >&2; exit 99; }
if [ -n "${MOCK_EVIL_TGZ:-}" ]; then cat "$MOCK_EVIL_TGZ"; exit 0; fi
# Like sshd: the forced command runs, whatever the client asked for.
HOME="$MOCK_SERVER_HOME" exec bash -c "$forced"
EOF
  chmod +x "$bin"/*
}

# ---------- fresh test world ----------
new_world() {
  W="$(mktemp -d)"
  W="$(cd "$W" && pwd -P)"
  export HOME="$W/home" MOCK_LOG="$W/mock.log" MOCK_SERVER_HOME="$W/server-home"
  mkdir -p "$HOME/.ssh" "$MOCK_SERVER_HOME/.ssh" "$W/srv/export" "$W/srv/backups" "$W/proton"
  echo "ssh-ed25519 AAAAothermachinekey admin@laptop" >"$MOCK_SERVER_HOME/.ssh/authorized_keys"
  ssh-keygen -q -t ed25519 -N "" -C admin -f "$HOME/.ssh/admin"
  export MOCK_ADMIN_KEY="$HOME/.ssh/admin"
  : >"$MOCK_LOG"
  # sample server data (invented)
  mkdir -p "$W/srv/export/2026-11-20_demo-contract"
  echo '{"event":"signed"}' >"$W/srv/export/2026-11-20_demo-contract/events.json"
  echo "PDF-DEMO" >"$W/srv/export/2026-11-20_demo-contract/signed.pdf"
  echo "enc-db" >"$W/srv/backups/db-20261128-031501.sql.gz.age"
  echo "enc-files" >"$W/srv/backups/files-20261128-031501.tar.gz.age"
  echo "partial" >"$W/srv/backups/db-20261129-031501.sql.gz.age.part"
  echo "notes" >"$W/srv/backups/README.txt"
  cat >"$W/config.sh" <<EOF
SERVER="demo@server.example.com"
ADMIN_KEY="$HOME/.ssh/admin"
PROTON="$W/proton"
REMOTE_EXPORT="$W/srv/export"
REMOTE_BACKUPS="$W/srv/backups"
EOF
  export SIGNUDOC_PULL_CONFIG="$W/config.sh" SIGNUDOC_PULL_WAIT=0
  unset MOCK_EVIL_TGZ MOCK_KEX
}
APPDIR_OF() { echo "$HOME/.local/share/signudoc"; }
key_lines() { grep -c 'signudoc-' "$MOCK_SERVER_HOME/.ssh/authorized_keys"; }

MOCKBIN="$(mktemp -d)"
make_mocks "$MOCKBIN"
export PATH="$MOCKBIN:$PATH"

echo "== setup-pull.sh --dry-run"
new_world
out=$(bash "$REPO/setup-pull.sh" --dry-run 2>&1)
rc=$?
check "dry run exits 0" '[ $rc -eq 0 ]'
check "dry run says nothing changes" 'echo "$out" | grep -q "Nothing was changed"'
check "dry run shows restricted key line" 'echo "$out" | grep -q "restrict,command=\"tar -C $W/srv/export"'
check "dry run creates no keys" '[ ! -f "$HOME/.ssh/signudoc_pull" ]'
check "dry run installs nothing" '[ ! -d "$(APPDIR_OF)" ]'
check "dry run contacts no server" '! grep -q "^ssh" "$MOCK_LOG"'
check "dry run shows post-quantum key exchange" 'echo "$out" | grep -q "Key exchange:    post-quantum hybrid (mlkem768x25519-sha256,sntrup761x25519-sha512@openssh.com), SSH_PQ=prefer"'

echo "== setup-pull.sh (full run)"
out=$(bash "$REPO/setup-pull.sh" 2>&1)
rc=$?
[ $rc -eq 0 ] || echo "$out"
check "setup exits 0" '[ $rc -eq 0 ]'
check "pull keys created" '[ -f "$HOME/.ssh/signudoc_pull" ] && [ -f "$HOME/.ssh/signudoc_backup" ]'
check "two key lines on server" '[ "$(key_lines)" -eq 2 ]'
check "unrelated server key kept" 'grep -q "admin@laptop" "$MOCK_SERVER_HOME/.ssh/authorized_keys"'
check "server keys are restricted" '[ "$(grep -c "^restrict,command=" "$MOCK_SERVER_HOME/.ssh/authorized_keys")" -eq 2 ]'
check "contracts copied locally" '[ -f "$HOME/SignuDoc-Contracts/2026-11-20_demo-contract/signed.pdf" ]'
check "contracts copied to Proton" '[ -f "$W/proton/SignuDoc-Contracts/2026-11-20_demo-contract/events.json" ]'
check "backups copied locally" '[ -f "$HOME/SignuDoc-Backups/db-20261128-031501.sql.gz.age" ]'
check "backups copied to Proton" '[ -f "$W/proton/SignuDoc-Backups/files-20261128-031501.tar.gz.age" ]'
check "unfinished *.part skipped" '[ ! -e "$HOME/SignuDoc-Backups/db-20261129-031501.sql.gz.age.part" ]'
check "non-.age files skipped" '[ ! -e "$HOME/SignuDoc-Backups/README.txt" ]'
check "settings file is private" '[ "$(ls -l "$(APPDIR_OF)/settings.sh" | cut -c1-10)" = "-rw-------" ]'
check "two launch agents written" '[ -f "$HOME/Library/LaunchAgents/com.example.signudoc-pull.plist" ] && [ -f "$HOME/Library/LaunchAgents/com.example.signudoc-backup.plist" ]'
check "jobs started" '[ "$(grep -c "launchctl bootstrap" "$MOCK_LOG")" -eq 2 ]'
PQ_PREFER="kex=^mlkem768x25519-sha256,sntrup761x25519-sha512@openssh.com"
check "admin connection prefers post-quantum" 'grep -q "^ssh admin .* $PQ_PREFER$" "$MOCK_LOG"'
check "contracts pull prefers post-quantum" 'grep -q "^ssh signudoc_pull .* $PQ_PREFER$" "$MOCK_LOG"'
check "backups pull prefers post-quantum" 'grep -q "^ssh signudoc_backup .* $PQ_PREFER$" "$MOCK_LOG"'
check "no connection without the option" '! grep "^ssh" "$MOCK_LOG" | grep -q "kex=default"'
check "SSH_PQ saved in settings" 'grep -q "^SSH_PQ=prefer$" "$(APPDIR_OF)/settings.sh"'

echo "== restrictions"
check "pull key cannot read backups" '[ -z "$(ssh -i "$HOME/.ssh/signudoc_pull" demo@server.example.com "cat $W/srv/backups/db-20261128-031501.sql.gz.age" | tar -tzf - 2>/dev/null | grep db-)" ]'
check "pull key cannot run other commands" '! ssh -i "$HOME/.ssh/signudoc_pull" demo@server.example.com "echo HACKED" 2>/dev/null | grep -q HACKED'

echo "== re-run with ALLOW_FROM (idempotent, restriction replaced)"
echo 'ALLOW_FROM="203.0.113.7"' >>"$W/config.sh"
out=$(bash "$REPO/setup-pull.sh" 2>&1)
rc=$?
check "re-run exits 0" '[ $rc -eq 0 ]'
check "still exactly two key lines" '[ "$(key_lines)" -eq 2 ]'
check "both lines carry from=" '[ "$(grep -c "^restrict,from=\"203.0.113.7\",command=" "$MOCK_SERVER_HOME/.ssh/authorized_keys")" -eq 2 ]'
check "old unrestricted-origin lines gone" '[ "$(grep -c "^restrict,command=" "$MOCK_SERVER_HOME/.ssh/authorized_keys")" -eq 0 ]'
check "server keeps a backup of authorized_keys" 'ls "$MOCK_SERVER_HOME/.ssh/" | grep -q "authorized_keys.bak-"'

echo "== pull-contracts.sh"
P="$(APPDIR_OF)/pull-contracts.sh"
echo "NEW" >"$W/srv/export/2026-11-29_new.json"
out=$(bash "$P" --dry-run 2>&1)
rc=$?
check "dry run exits 0" '[ $rc -eq 0 ]'
check "dry run lists the new file" 'echo "$out" | grep -q "2026-11-29_new.json"'
check "dry run copies nothing" '[ ! -e "$HOME/SignuDoc-Contracts/2026-11-29_new.json" ]'
rm -rf "$W/srv/export/2026-11-20_demo-contract"
echo "changed" >"$W/srv/export/2026-11-29_new.json"
bash "$P" >/dev/null 2>&1
rc=$?
check "pull exits 0" '[ $rc -eq 0 ]'
check "new file arrives" '[ "$(cat "$HOME/SignuDoc-Contracts/2026-11-29_new.json")" = "changed" ]'
check "file deleted on server stays local" '[ -f "$HOME/SignuDoc-Contracts/2026-11-20_demo-contract/signed.pdf" ]'

echo "== pull-backups.sh"
B="$(APPDIR_OF)/pull-backups.sh"
bash "$B" now >/dev/null 2>&1 # sets the 6-hour mark
echo "TAMPERED" >"$W/srv/backups/db-20261128-031501.sql.gz.age"
echo "enc-new" >"$W/srv/backups/db-20261129-031501.sql.gz.age"
n_before=$(grep -c "^ssh" "$MOCK_LOG")
bash "$B" >/dev/null 2>&1
check "throttled run skips the server" '[ "$(grep -c "^ssh" "$MOCK_LOG")" -eq "$n_before" ]'
out=$(bash "$B" now 2>&1)
rc=$?
check "forced run exits 0" '[ $rc -eq 0 ]'
check "new backup arrives" '[ -f "$W/proton/SignuDoc-Backups/db-20261129-031501.sql.gz.age" ]'
check "existing backup never overwritten" '[ "$(cat "$HOME/SignuDoc-Backups/db-20261128-031501.sql.gz.age")" = "enc-db" ]'
for f in "$W"/srv/backups/db-*.age; do set_age_days "$f" 5; done
: >"$MOCK_LOG"
out=$(bash "$B" now 2>&1)
check "warns about old database backup" 'echo "$out" | grep -q "No database backup from the last 2 days"'
check "shows a macOS notification" 'grep -q "^osascript" "$MOCK_LOG"'

echo "== post-quantum key exchange"
: >"$MOCK_LOG"
MOCK_KEX="curve25519-sha256 sntrup761x25519-sha512@openssh.com" bash "$P" >/dev/null 2>&1
rc=$?
check "older ssh: only the algorithms it knows" '[ $rc -eq 0 ] && grep -q "kex=^sntrup761x25519-sha512@openssh.com$" "$MOCK_LOG"'
: >"$MOCK_LOG"
MOCK_KEX="curve25519-sha256 ecdh-sha2-nistp256" bash "$P" >/dev/null 2>&1
rc=$?
check "no post-quantum in ssh: falls back (prefer)" '[ $rc -eq 0 ] && grep -q "kex=default$" "$MOCK_LOG"'
echo "SSH_PQ=require" >>"$(APPDIR_OF)/settings.sh"
: >"$MOCK_LOG"
bash "$P" >/dev/null 2>&1
rc=$?
check "require: only post-quantum, no classical fallback" '[ $rc -eq 0 ] && grep -q "kex=mlkem768x25519-sha256,sntrup761x25519-sha512@openssh.com$" "$MOCK_LOG"'
: >"$MOCK_LOG"
out=$(MOCK_KEX="curve25519-sha256" bash "$P" 2>&1)
rc=$?
check "require without post-quantum ssh refuses" '[ $rc -ne 0 ] && echo "$out" | grep -q "SSH_PQ=require"'
check "require without post-quantum contacts no server" '! grep -q "^ssh" "$MOCK_LOG"'
echo "SSH_PQ=off" >>"$(APPDIR_OF)/settings.sh"
: >"$MOCK_LOG"
bash "$P" >/dev/null 2>&1
check "off: ssh defaults" 'grep -q "kex=default$" "$MOCK_LOG"'
echo "SSH_PQ=prefer" >>"$(APPDIR_OF)/settings.sh"

echo "== path traversal from a malicious server"
EVIL="$W/evil.tgz"
python3 - "$EVIL" "$W/escaped.txt" <<'PY'
import io, sys, tarfile
out, target = sys.argv[1], sys.argv[2]
with tarfile.open(out, "w:gz") as t:
    for name in ("../../../../../../../.." + target, target):
        data = b"evil"
        info = tarfile.TarInfo(name); info.size = len(data)
        t.addfile(info, io.BytesIO(data))
PY
export MOCK_EVIL_TGZ="$EVIL"
bash "$P" >/dev/null 2>&1
unset MOCK_EVIL_TGZ
check "no file written outside the target" '[ ! -e "$W/escaped.txt" ]'

echo "== setup-app.sh"
out=$(printf '\n' | bash "$REPO/setup-app.sh" 2>&1)
rc=$?
[ $rc -eq 0 ] || echo "$out"
check "setup-app exits 0" '[ $rc -eq 0 ]'
check "app built" '[ -f "$HOME/Applications/SignuDoc Sync.app/Contents/Info.plist" ]'
check "app job written" '[ -f "$HOME/Library/LaunchAgents/com.example.signudoc-app.plist" ]'
check "old jobs moved aside, not deleted" '[ -f "$(APPDIR_OF)/old/com.example.signudoc-pull.plist" ] && [ ! -f "$HOME/Library/LaunchAgents/com.example.signudoc-pull.plist" ]'

echo "== uninstall.sh"
out=$(bash "$REPO/uninstall.sh" --dry-run --remove-server-keys 2>&1)
rc=$?
check "uninstall dry run exits 0" '[ $rc -eq 0 ]'
check "uninstall dry run removes nothing" '[ -d "$HOME/Applications/SignuDoc Sync.app" ] && [ "$(key_lines)" -eq 2 ]'
out=$(bash "$REPO/uninstall.sh" --remove-server-keys 2>&1)
rc=$?
[ $rc -eq 0 ] || echo "$out"
check "uninstall exits 0" '[ $rc -eq 0 ]'
check "app and jobs removed" '[ ! -d "$HOME/Applications/SignuDoc Sync.app" ] && [ ! -f "$HOME/Library/LaunchAgents/com.example.signudoc-app.plist" ]'
check "scripts removed" '[ ! -f "$(APPDIR_OF)/pull-contracts.sh" ] && [ ! -f "$(APPDIR_OF)/ssh-pq.sh" ] && [ ! -f "$(APPDIR_OF)/settings.sh" ]'
check "server key lines removed" '[ "$(key_lines)" -eq 0 ]'
check "unrelated server key still there" 'grep -q "admin@laptop" "$MOCK_SERVER_HOME/.ssh/authorized_keys"'
check "local pull keys removed" '[ ! -f "$HOME/.ssh/signudoc_pull" ]'
check "contracts and backups untouched" '[ -f "$HOME/SignuDoc-Contracts/2026-11-29_new.json" ] && [ -f "$W/proton/SignuDoc-Backups/db-20261128-031501.sql.gz.age" ]'

echo "== input checks"
new_world
mv "$W/config.sh" "$W/config.off"
out=$(bash "$REPO/setup-pull.sh" 2>&1)
rc=$?
check "missing config aborts" '[ $rc -ne 0 ] && echo "$out" | grep -q "config.sh is missing"'
mv "$W/config.off" "$W/config.sh"
echo 'REMOTE_EXPORT="/opt/x; rm -rf /"' >>"$W/config.sh"
out=$(bash "$REPO/setup-pull.sh" 2>&1)
rc=$?
check "unsafe server path aborts" '[ $rc -ne 0 ] && echo "$out" | grep -q "may only use"'
new_world
rm -rf "$W/srv/backups"
out=$(bash "$REPO/setup-pull.sh" 2>&1)
rc=$?
check "missing server folder aborts" '[ $rc -ne 0 ] && echo "$out" | grep -q "Missing on server"'
check "nothing registered after abort" '[ "$(key_lines)" -eq 0 ]'
new_world
echo 'SSH_PQ="maybe"' >>"$W/config.sh"
out=$(bash "$REPO/setup-pull.sh" --dry-run 2>&1)
rc=$?
check "invalid SSH_PQ aborts" '[ $rc -ne 0 ] && echo "$out" | grep -q "SSH_PQ must be"'
new_world
echo 'SSH_PQ="require"' >>"$W/config.sh"
out=$(MOCK_KEX="curve25519-sha256" bash "$REPO/setup-pull.sh" 2>&1)
rc=$?
check "setup with require and no post-quantum ssh aborts" '[ $rc -ne 0 ] && [ "$(key_lines)" -eq 0 ] && [ ! -f "$HOME/.ssh/signudoc_pull" ]'

echo "== server/backup-example.sh"
if command -v age >/dev/null 2>&1 && command -v age-keygen >/dev/null 2>&1; then
  new_world
  age-keygen -o "$W/age.key" 2>/dev/null
  REC=$(age-keygen -y "$W/age.key")
  rm -f "$W"/srv/backups/*.part
  mkdir -p "$W/uploads"
  echo "upload" >"$W/uploads/a.pdf"
  echo "old" >"$W/srv/backups/db-20261001-031501.sql.gz.age"
  set_age_days "$W/srv/backups/db-20261001-031501.sql.gz.age" 20
  out=$(AGE_RECIPIENT="$REC" DB_DUMP_CMD='echo "DUMP OK"' BACKUP_DIR="$W/srv/backups" FILES_DIR="$W/uploads" \
    bash "$REPO/server/backup-example.sh" 2>&1)
  rc=$?
  check "backup exits 0" '[ $rc -eq 0 ]'
  db=$(echo "$out" | sed -n 's/^Backup ok: //p')
  check "database backup decrypts" '[ "$(age -d -i "$W/age.key" "$db" | gzip -dc)" = "DUMP OK" ]'
  check "files backup written" 'ls "$W"/srv/backups/files-*.tar.gz.age >/dev/null 2>&1'
  check "old backup removed (KEEP_DAYS)" '[ ! -e "$W/srv/backups/db-20261001-031501.sql.gz.age" ]'
  check "no leftover .part" '! ls "$W"/srv/backups/*.part >/dev/null 2>&1'
  out=$(AGE_RECIPIENT="$REC" DB_DUMP_CMD='false' BACKUP_DIR="$W/srv/backups" bash "$REPO/server/backup-example.sh" 2>&1)
  rc=$?
  check "failed dump is reported" '[ $rc -ne 0 ]'
  out=$(DB_DUMP_CMD='echo x' BACKUP_DIR="$W/srv/backups" bash "$REPO/server/backup-example.sh" 2>&1)
  rc=$?
  check "missing recipient aborts" '[ $rc -ne 0 ] && echo "$out" | grep -q "AGE_RECIPIENT or AGE_RECIPIENT_FILE"'
  age-keygen -pq=false -o "$W/classic.key" 2>/dev/null || age-keygen -o "$W/classic.key" 2>/dev/null
  out=$(AGE_RECIPIENT="$(age-keygen -y "$W/classic.key")" DB_DUMP_CMD='echo x' BACKUP_DIR="$W/srv/backups" \
    bash "$REPO/server/backup-example.sh" 2>&1)
  check "classic key: warning" 'echo "$out" | grep -q "not a post-quantum key"'
  if age-keygen -pq -o "$W/pq.key" 2>/dev/null; then
    age-keygen -y "$W/pq.key" >"$W/pq.pub"
    out=$(AGE_RECIPIENT_FILE="$W/pq.pub" DB_DUMP_CMD='echo "PQ DUMP"' BACKUP_DIR="$W/srv/backups" \
      bash "$REPO/server/backup-example.sh" 2>&1)
    rc=$?
    db=$(echo "$out" | sed -n 's/^Backup ok: //p')
    check "post-quantum backup exits 0" '[ $rc -eq 0 ]'
    check "post-quantum key: no warning" '! echo "$out" | grep -q "WARNING"'
    check "post-quantum backup decrypts" '[ "$(age -d -i "$W/pq.key" "$db" | gzip -dc)" = "PQ DUMP" ]'
    check "file header is ML-KEM hybrid" 'grep -aq "mlkem768x25519" "$db"'
  else
    echo "  skip post-quantum backup (age older than 1.3)"
  fi
else
  echo "  skip (age not installed)"
fi

echo
echo "Passed: $PASS  Failed: $FAIL"
[ "$FAIL" -eq 0 ]
