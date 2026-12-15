#!/bin/bash
# End-to-end test in a sandbox: real daemon + helper in dry-run mode (no root, no real pmset changes).
# Proves: hooks reach the daemon, the macOS power assertion is taken and released,
# the helper is asked to keep the lid awake, and the helper watchdog lets go when the daemon dies.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release >/dev/null
BIN="$PWD/.build/release/lidrun"
SANDBOX="$(mktemp -d /tmp/lidrun-it.XXXX)"
export LIDRUN_HOME="$SANDBOX/home"
export LIDRUN_HELPER_SOCKET="$SANDBOX/helper.sock"
pass=0; fail=0
ok()   { echo "  PASS  $1"; pass=$((pass+1)); }
bad()  { echo "  FAIL  $1"; fail=$((fail+1)); }
check(){ if eval "$2"; then ok "$1"; else bad "$1"; fi; }
# Only count the sandbox daemon's assertion (an installed lidrun may hold its own).
assertion_held() { local a; a="$(pmset -g assertions)"; [[ "$a" == *"pid ${DPID}("*"lidrun:"* ]]; }
cleanup() { kill "${DPID:-0}" "${HPID:-0}" 2>/dev/null || true; rm -rf "$SANDBOX"; }
trap cleanup EXIT

echo "sandbox: $SANDBOX"
"$BIN" helper run --dry-run --uid "$(id -u)" 2>/dev/null & HPID=$!
sleep 0.5
"$BIN" daemon run & DPID=$!
sleep 1.5

hook() { # event [session] [extra json]
  printf '{"hook_event_name":"%s","session_id":"%s","cwd":"/tmp/demo-project"%s}' "$1" "${2:-it-1}" "${3:-}" | "$BIN" hook claude
}

echo "1. idle"
check "status says idle" '"$BIN" status | grep -q "^Idle"'
check "no power assertion" '! assertion_held'

echo "2. agent starts working"
hook UserPromptSubmit
sleep 0.3
check "status holds awake, lid closed too" '"$BIN" status | grep -q "HOLDING AWAKE, lid closed too"'
check "macOS power assertion taken (pmset -g assertions)" 'assertion_held'
sleep 0.3
check "helper told to disable lid sleep" 'grep -q "\[dry-run\] pmset -a disablesleep 1" "$LIDRUN_HOME/logs/helper-dry-run.log"'

echo "3. tool call then turn ends"
hook PreToolUse it-1 ',"tool_name":"Bash"'
check "tool in flight shown" '"$BIN" status | grep -q "running Bash"'
hook PostToolUse it-1 ',"tool_name":"Bash"'
hook Stop
sleep 0.3
check "released after Stop" '"$BIN" status | grep -q "^Idle"'
check "power assertion released" '! assertion_held'
sleep 0.3
check "helper restored lid sleep" 'grep -q "normal sleep restored: daemon released" "$LIDRUN_HOME/logs/helper-dry-run.log"'

echo "4. waiting for permission keeps holding (grace period)"
hook UserPromptSubmit
hook PermissionRequest
check "waiting run still holds" '"$BIN" status | grep -q "waiting for you"'
"$BIN" config set batteryFloorPercent 20 >/dev/null
hook Stop

echo "5. off switch"
"$BIN" off >/dev/null
hook UserPromptSubmit
sleep 0.2
check "off: no hold even while working" '"$BIN" status | grep -q "lidrun is OFF" && ! assertion_held'
"$BIN" on >/dev/null
sleep 0.2
check "on again: holds for the running agent" 'assertion_held'

echo "6. stay-awake"
hook Stop
"$BIN" stay-awake 5 >/dev/null
check "stay-awake holds with no agents" 'assertion_held'
"$BIN" stay-awake off >/dev/null
check "stay-awake off releases" '! assertion_held'
"$BIN" stay-awake always >/dev/null
check "stay-awake always holds (caffeinate mode)" 'assertion_held && "$BIN" status | grep -q "kept awake until you turn it off"'
check "always mode also holds lid sleep off" 'tail -n 3 "$LIDRUN_HOME/logs/helper-dry-run.log" | grep -q "disablesleep 1"'
"$BIN" stay-awake off >/dev/null
check "always mode turns off" '! assertion_held'

echo "7. hook never breaks the agent"
check "bad JSON exits 0 silently" '[ -z "$(echo nope | "$BIN" hook claude)" ]'
kill "$DPID"; wait "$DPID" 2>/dev/null || true
check "daemon down: hook still exits 0 fast" 'echo "{\"hook_event_name\":\"Stop\",\"session_id\":\"x\"}" | "$BIN" hook claude'

echo "8. watchdog: daemon dies while holding -> helper lets go within 30 s"
"$BIN" daemon run & DPID=$!
sleep 1
hook UserPromptSubmit it-2
sleep 6
check "helper holding again" 'tail -n 3 "$LIDRUN_HOME/logs/helper-dry-run.log" | grep -q "disablesleep 1"'
kill -9 "$DPID"; wait "$DPID" 2>/dev/null || true
start=$(date +%s)
for _ in $(seq 1 45); do
  grep -q "watchdog: no check-in" "$LIDRUN_HOME/logs/helper-dry-run.log" && break; sleep 1
done
took=$(( $(date +%s) - start ))
check "watchdog restored normal sleep after ${took}s (limit 30s + 5s tick)" 'grep -q "watchdog: no check-in" "$LIDRUN_HOME/logs/helper-dry-run.log" && [ $took -le 36 ]'

echo
echo "helper log:"; sed 's/^/    /' "$LIDRUN_HOME/logs/helper-dry-run.log"
echo "daemon log:"; sed 's/^/    /' "$LIDRUN_HOME/logs/daemon.log"
echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
