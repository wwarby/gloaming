#!/bin/zsh
# End-to-end test of a built Gloaming.app on this Mac's real display.
#
#   Tests/Functional/functional-test.sh [path/to/Gloaming.app]
#
# Needs the user to leave the keyboard and trackpad alone: each phase waits
# (up to PHASE_TIMEOUT) for enough idle time. Touching the Mac mid-phase just
# restarts that wait. Uses short test delays, then restores the app's
# settings keys it changed (or removes them if they were absent). Don't change
# Gloaming's settings from the menu while it runs.
#
# Checks: dim then black on idle; screencapture shows real content while
# black; input restores the exact brightness; power assertions are held;
# kill -9 while dimmed restores brightness and relaunches (watchdog);
# a hung app (SIGSTOP) while dimmed is restored, killed and relaunched;
# SIGTERM restores and does not relaunch.
set -u
ROOT=${0:A:h:h:h}
APP=${1:-$ROOT/scratch/DerivedData/Build/Products/Debug/Gloaming.app}
APP=${APP:A}
BID=com.wwarby.gloaming
PHASE_TIMEOUT=${PHASE_TIMEOUT:-900}
OUT=$ROOT/scratch/functional
mkdir -p $OUT
PROBE=$OUT/probe
swiftc -O $ROOT/Tests/Functional/probe.swift -o $PROBE || exit 1

fails=0
pass() { print "PASS $1" }
fail() { print "FAIL $1"; fails=$((fails + 1)) }
bright() { $PROBE brightness }
app_pid() { pgrep -f "$APP/Contents/MacOS/Gloaming" | head -1 }
# The relaunched app re-dims almost at once if the user is still idle, so the
# watchdog's restore is checked in its log rather than by sampling brightness.
watchdog_logged() {  # since-timestamp pattern timeout
  local deadline=$((SECONDS + $3))
  while (( SECONDS < deadline )); do
    /usr/bin/log show --start "$1" --info --style compact \
      --predicate 'subsystem == "com.wwarby.gloaming" AND category == "watchdog"' 2>/dev/null | grep -q "$2" && return 0
    sleep 1
  done
  return 1
}
now_ts() { date '+%Y-%m-%d %H:%M:%S' }

# Waits until brightness satisfies a python expression in b, or times out.
wait_bright() {  # expr timeout
  local deadline=$((SECONDS + $2))
  while (( SECONDS < deadline )); do
    local b=$(bright)
    python3 -c "b=$b; import sys; sys.exit(0 if ($1) else 1)" && return 0
    sleep 0.2
  done
  return 1
}

# Save exactly the keys the test overwrites, so cleanup can put them back or
# remove them. (Importing an exported plist doesn't remove keys that were
# absent, which once left the test's 10-second delay in a real install.)
OLD_SETTINGS=$(defaults export $BID - 2>/dev/null | python3 -c "
import plistlib, sys
try: print(plistlib.loads(sys.stdin.buffer.read()).get('settings.v1', b'').hex())
except Exception: pass" || true)
OLD_LOGIN=$(defaults read $BID loginItemSetUp 2>/dev/null || true)
cleanup() {
  local pid=$(app_pid); [[ -n $pid ]] && kill $pid 2>/dev/null
  sleep 1
  if [[ -n $OLD_SETTINGS ]]; then defaults write $BID settings.v1 -data $OLD_SETTINGS
  else defaults delete $BID settings.v1 2>/dev/null; fi
  if [[ -n $OLD_LOGIN ]]; then defaults write $BID loginItemSetUp -bool $OLD_LOGIN
  else defaults delete $BID loginItemSetUp 2>/dev/null; fi
  [[ -n ${B0:-} ]] && $PROBE set $B0
}
trap cleanup EXIT

pkill -f "$APP/Contents/MacOS/Gloaming" 2>/dev/null; sleep 1
B0=$(bright)
print "original brightness $B0"
SETTINGS='{"keepAwake":true,"dimmingEnabled":true,"dimDelay":10,"blackDelay":5,"dimLevel":0.1,"fadeDuration":1,"ignoreSyntheticInput":false}'
defaults write $BID settings.v1 -data $(print -n $SETTINGS | xxd -p | tr -d '\n')
defaults write $BID loginItemSetUp -bool true

launch() { open -g $APP; sleep 2 }
launch
[[ -n $(app_pid) ]] && pass "app launched" || { fail "app launched"; exit 1 }
pgrep -f gloaming-watchdog >/dev/null && pass "watchdog running" || fail "watchdog running"
pmset -g assertions | grep -q "Gloaming keeps the Mac awake" && pass "power assertions held" || fail "power assertions held"

DIM=$(python3 -c "print(min($B0, 0.1))")
print "waiting for idle dim (leave the Mac alone)…"
wait_bright "abs(b-$DIM) < 0.002" $PHASE_TIMEOUT && pass "dims to $DIM" || fail "dims to $DIM"
wait_bright "b == 0" $PHASE_TIMEOUT && pass "goes black" || fail "goes black"

screencapture -x $OUT/black.png
python3 - $OUT/black.png <<'EOF' && pass "screenshot while black shows real content" || fail "screenshot while black shows real content"
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("L").resize((320, 200))
mean = sum(im.getdata()) / (320 * 200)
print(f"  screenshot mean luminance {mean:.1f}")
sys.exit(0 if mean > 3 else 1)
EOF

$PROBE move
wait_bright "abs(b-$B0) < 0.002" 2 && pass "input restores exact brightness" || fail "input restores exact brightness"

print "waiting for dim before kill -9…"
wait_bright "b < $B0 - 0.05" $PHASE_TIMEOUT
OLD=$(app_pid); T=$(now_ts); kill -9 $OLD
watchdog_logged "$T" "app exited unexpectedly: restored brightness on [1-9]" 10 && pass "kill -9 while dimmed restores brightness" || fail "kill -9 while dimmed restores brightness"
sleep 4
NEW=$(app_pid)
[[ -n $NEW && $NEW != $OLD ]] && pass "watchdog relaunched app" || fail "watchdog relaunched app"

print "waiting for dim before hang test…"
wait_bright "b < $B0 - 0.05" $PHASE_TIMEOUT
OLD=$(app_pid); T=$(now_ts); kill -STOP $OLD
watchdog_logged "$T" "app hung: restored brightness on [1-9]" 25 && pass "hung app while dimmed is restored" || fail "hung app while dimmed is restored"
sleep 4
NEW=$(app_pid)
[[ -n $NEW && $NEW != $OLD ]] && pass "hung app killed and relaunched" || fail "hung app killed and relaunched"

print "waiting for dim before SIGTERM…"
wait_bright "b < $B0 - 0.05" $PHASE_TIMEOUT
[[ -n $(app_pid) ]] && pass "app is running before SIGTERM" || fail "app is running before SIGTERM"
kill -TERM $(app_pid)
wait_bright "abs(b-$B0) < 0.002" 3 && pass "SIGTERM restores brightness" || fail "SIGTERM restores brightness"
sleep 4
[[ -z $(app_pid) ]] && pass "SIGTERM does not relaunch" || fail "SIGTERM does not relaunch"
pgrep -f gloaming-watchdog >/dev/null && fail "watchdog exits with app" || pass "watchdog exits with app"

print "\n$fails failure(s)"
exit $fails
