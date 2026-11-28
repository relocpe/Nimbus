#!/bin/bash
# Smoke run of the built Nimbus.app on a hosted macOS runner. CI only, not part of the app.
# Needs build/macos/Nimbus.app. Writes screenshots, CPU samples and a summary to smoke-out/.
set -u

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT="${SMOKE_OUT:-$ROOT/smoke-out}"
APP="$ROOT/build/macos/Nimbus.app"
mkdir -p "$OUT/shots" "$OUT/frames"
: > "$OUT/smoke.log"
: > "$OUT/osascript-errors.log"
FAIL=0

note() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "$OUT/smoke.log"; }
now() { date +%s; }
# osascript with a hard timeout: a missing permission must not hang the job
ax() { perl -e 'alarm shift; exec @ARGV' 25 /usr/bin/osascript "$@" 2>>"$OUT/osascript-errors.log"; }

rect_of_item() {
  ax -e 'tell application "System Events" to tell process "Nimbus" to tell menu bar 2 to return (position of menu bar item 1) & (size of menu bar item 1)' | tr -d ' \r'
}
click_item() {
  ax -e 'tell application "System Events" to tell process "Nimbus" to click menu bar item 1 of menu bar 2' >/dev/null
}
window_count() {
  ax -e 'tell application "System Events" to tell process "Nimbus" to return count of windows' | tr -d ' \r'
}
shot() { /usr/sbin/screencapture -x "$OUT/shots/$1.png" 2>>"$OUT/osascript-errors.log"; }
strip() { /usr/sbin/screencapture -x -R"0,0,$SCREEN_W,32" "$OUT/shots/$1.png" 2>>"$OUT/osascript-errors.log"; }

# frames LABEL COUNT GAP: crops of the status item, hashed to tell a moving sweep from a still glyph
frames() {
  local label=$1 count=$2 gap=$3 i
  : > "$OUT/frames/$label.md5"
  for i in $(seq 1 "$count"); do
    /usr/sbin/screencapture -x -R"$ITEM_X,0,$ITEM_W,$ITEM_H" "$OUT/frames/$label-$i.png" 2>>"$OUT/osascript-errors.log"
    /sbin/md5 -q "$OUT/frames/$label-$i.png" >> "$OUT/frames/$label.md5"
    sleep "$gap"
  done
  DISTINCT=$(sort -u "$OUT/frames/$label.md5" | wc -l | tr -d ' ')
  note "frames $label: $DISTINCT distinct of $count"
  echo "$label,$DISTINCT,$count" >> "$OUT/frames.csv"
}

window_stats() {
  # mean and max of column 2 (cpu) and 3 (idle wakeups) for samples in [from, to)
  awk -F, -v a="$1" -v b="$2" '$1>=a && $1<b && $2 ~ /^[0-9.]+$/ { n++; c+=$2; w+=$3; if ($2>cm) cm=$2; if ($3>wm) wm=$3 }
    END { if (n) printf "%d,%.2f,%.1f,%.2f,%d", n, c/n, cm, w/n, wm; else printf "0,NA,NA,NA,NA" }' "$OUT/cpu.csv"
}

{
  echo "date: $(date)"
  sw_vers
  uname -m
  /usr/sbin/system_profiler SPDisplaysDataType 2>/dev/null | head -30
  /usr/bin/xcrun --show-sdk-version
  sysctl -n machdep.cpu.brand_string
  echo "screen: $(ax -e 'tell application "Finder" to get bounds of window of desktop')"
} > "$OUT/env.txt" 2>&1
BOUNDS=$(ax -e 'tell application "Finder" to get bounds of window of desktop' | tr -d ' \r')
SCREEN_W=$(echo "$BOUNDS" | cut -d, -f3)
case "$SCREEN_W" in ''|*[!0-9]*) SCREEN_W=1920 ;; esac

if [ ! -d "$APP" ]; then note "FAIL no $APP"; exit 1; fi

# the app has no test hook; it is started as shipped, without the privileged helper
pkill -x Nimbus 2>/dev/null
ls -1 "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null > "$OUT/reports-before.txt"
/usr/bin/open "$APP"
PID=""
for _ in $(seq 1 40); do
  PID=$(pgrep -x Nimbus | head -1)
  [ -n "$PID" ] && break
  sleep 0.5
done
if [ -z "$PID" ]; then
  note "FAIL Nimbus did not start"
  exit 1
fi
note "launched, pid $PID"
sleep 5

RECT=""
for _ in 1 2 3 4 5; do
  RECT=$(rect_of_item)
  case "$RECT" in *,*,*,*) break ;; esac
  sleep 2
done
note "status item rect: ${RECT:-none}"
if [ -n "$RECT" ] && [ "$(echo "$RECT" | tr ',' '\n' | wc -l | tr -d ' ')" = 4 ]; then
  ITEM_X=$(echo "$RECT" | cut -d, -f1); ITEM_H=$(echo "$RECT" | cut -d, -f4); ITEM_W=$(echo "$RECT" | cut -d, -f3)
  ITEM_X=$((ITEM_X - 2)); ITEM_W=$((ITEM_W + 4)); ITEM_H=$((ITEM_H + 4))
  echo "item_rect=$RECT" >> "$OUT/results.env"
else
  ITEM_X=$((SCREEN_W - 400)); ITEM_W=400; ITEM_H=32
  note "WARN no accessibility rect, cropping the right end of the menu bar"
  echo "item_rect=none" >> "$OUT/results.env"
fi
echo "pid_start=$PID" >> "$OUT/results.env"

# one sampler for the whole run: %CPU and idle wakeups per second from top, stamped with epoch seconds
rm -f "$OUT/.stop"
(
  while [ ! -f "$OUT/.stop" ]; do
    v=$(top -l 2 -s 1 -pid "$PID" -stats cpu,idlew 2>/dev/null | tail -n 1 | tr -s ' ' ',' | sed 's/^,//')
    echo "$(now),$v" >> "$OUT/cpu.csv"
    kill -0 "$PID" 2>/dev/null || sleep 1
  done
) &
SAMPLER=$!

strip 01-menubar-idle
shot 01-screen-idle
frames idle 8 0.2

# idle: panel closed, nothing running
T_IDLE_A=$(now)
sleep 30
T_IDLE_B=$(now)

# open the panel through the status item
click_item; sleep 2
echo "windows_after_open=$(window_count)" >> "$OUT/results.env"
shot 02-panel-open
strip 02-menubar-panel-open
T_PANEL_A=$(now)
sleep 6
T_PANEL_B=$(now)

# start "checking" without root: Cmd-Return asks for the bypass, the app marks itself busy while
# the system password dialog for the privileged script is up, and the glyph sweeps
ax -e 'tell application "System Events"' -e 'set frontmost of process "Nimbus" to true' -e 'delay 0.5' -e 'key code 36 using command down' -e 'end tell' >/dev/null
T0=$(now)
sleep 1.5
shot 03-panel-checking
click_item
sleep 2
ps -axo pid,comm | grep -E 'SecurityAgent|authorizationhost|coreauthd' | grep -v grep > "$OUT/auth-processes.txt"
note "auth processes: $(wc -l < "$OUT/auth-processes.txt" | tr -d ' ')"
strip 04-menubar-sweep
frames sweep-early 12 0.15
SWEEP_EARLY=$DISTINCT
if [ "$SWEEP_EARLY" -lt 3 ]; then
  note "no sweep after Cmd-Return, trying Cmd-T (strategy test)"
  click_item; sleep 1.5
  ax -e 'tell application "System Events"' -e 'set frontmost of process "Nimbus" to true' -e 'delay 0.5' -e 'key code 17 using command down' -e 'end tell' >/dev/null
  T0=$(now)
  sleep 1.5
  shot 03b-panel-test
  click_item
  sleep 2
  frames sweep-early-retry 12 0.15
  SWEEP_EARLY=$DISTINCT
fi
echo "t0_checking=$T0" >> "$OUT/results.env"

# mid-sweep
while [ "$(now)" -lt $((T0 + 8)) ]; do sleep 0.5; done
frames sweep-mid 10 0.15
strip 05-menubar-sweep-mid
while [ "$(now)" -lt $((T0 + 23)) ]; do sleep 0.5; done
# 23 s after the start: the cap (20 s) has passed with the panel closed
frames capped-a 12 0.15
CAPPED_A=$DISTINCT
strip 06-menubar-after-cap
while [ "$(now)" -lt $((T0 + 32)) ]; do sleep 0.5; done
frames capped-b 8 0.2
CAPPED_B=$DISTINCT
T_AFTER_B=$(now)
while [ "$(now)" -lt $((T0 + 36)) ]; do sleep 0.5; done

# M-08: opening the panel after the cap brings the sweep back, closing it freezes it at once
click_item; sleep 1.2
shot 07-panel-after-cap
frames reopen 10 0.15
REOPEN=$DISTINCT
click_item; sleep 0.6
frames reclose 10 0.15
RECLOSE=$DISTINCT

# M-19 / M-27: rapid open and close must not crash or leave the glyph running
for _ in $(seq 1 12); do click_item; sleep 0.15; done
sleep 1
if [ "$(window_count)" != 0 ] && [ "$(window_count)" != "" ]; then click_item; sleep 1; fi
frames after-rapid 10 0.15
AFTER_RAPID=$DISTINCT
sleep 5

# M-21: the same panel in the dark appearance
ax -e 'tell application "System Events" to tell appearance preferences to set dark mode to true' >/dev/null
sleep 2
click_item; sleep 1.5
shot 08-panel-dark
strip 08-menubar-dark
click_item; sleep 0.5
ax -e 'tell application "System Events" to tell appearance preferences to set dark mode to false' >/dev/null

sleep 3
touch "$OUT/.stop"
wait "$SAMPLER" 2>/dev/null

ALIVE=no
if kill -0 "$PID" 2>/dev/null; then ALIVE=yes; fi
PID_NOW=$(pgrep -x Nimbus | head -1)
ps -p "$PID" -o pid,etime,rss,state,command > "$OUT/ps-end.txt" 2>&1
ls -1 "$HOME/Library/Logs/DiagnosticReports" /Library/Logs/DiagnosticReports 2>/dev/null > "$OUT/reports-after.txt"
mkdir -p "$OUT/crash"
find "$HOME/Library/Logs/DiagnosticReports" /Library/Logs/DiagnosticReports -name 'Nimbus*' -newer "$OUT/env.txt" -exec cp {} "$OUT/crash/" \; 2>/dev/null
CRASHES=$(find "$OUT/crash" -type f | wc -l | tr -d ' ')
/usr/bin/log show --last 15m --style compact --predicate 'process == "Nimbus"' 2>/dev/null | tail -n 400 > "$OUT/nimbus-oslog.txt"

IDLE=$(window_stats "$T_IDLE_A" "$T_IDLE_B")
PANEL=$(window_stats "$T_PANEL_A" "$T_PANEL_B")
SWEEP=$(window_stats $((T0 + 4)) $((T0 + 19)))
AFTER=$(window_stats $((T0 + 24)) "$T_AFTER_B")
IDLE_MEAN=$(echo "$IDLE" | cut -d, -f2)
SWEEP_MEAN=$(echo "$SWEEP" | cut -d, -f2)
AFTER_MEAN=$(echo "$AFTER" | cut -d, -f2)

row() {
  local n cm cx wm wx
  IFS=, read -r n cm cx wm wx <<EOF2
$2
EOF2
  echo "| $1 | $n | $cm | $cx | $wm | $wx |"
}
verdict() { if [ "$1" = yes ]; then echo ok; else echo "NOT OBSERVED"; fi; }
SWEEP_SEEN=no; [ "$SWEEP_EARLY" -ge 3 ] && SWEEP_SEEN=yes
CAP_SEEN=no; [ "$CAPPED_A" -le 2 ] && [ "$CAPPED_B" -le 2 ] && CAP_SEEN=yes
REOPEN_SEEN=no; [ "$REOPEN" -ge 3 ] && REOPEN_SEEN=yes
RECLOSE_STILL=no; [ "$RECLOSE" -le 2 ] && RECLOSE_STILL=yes
RAPID_STILL=no; [ "$AFTER_RAPID" -le 2 ] && RAPID_STILL=yes

{
  echo "## Nimbus macOS smoke"
  echo
  echo "Runner: $(uname -m), macOS $(sw_vers -productVersion) (build $(sw_vers -buildVersion)), screen width $SCREEN_W"
  echo "Process: pid $PID, alive at end: $ALIVE (pid now: ${PID_NOW:-none}), crash reports: $CRASHES"
  echo
  echo "| Window | samples | CPU mean % | CPU max % | wakeups/s mean | wakeups/s max |"
  echo "|---|---:|---:|---:|---:|---:|"
  row "idle, panel closed, not checking (30 s)" "$IDLE"
  row "panel open, not checking (6 s)" "$PANEL"
  row "sweep, panel closed (t0+4..t0+19 s)" "$SWEEP"
  row "after the 20 s cap, panel closed (t0+24 s..)" "$AFTER"
  echo
  echo "Distinct menu-bar glyph frames (more than 2 means the glyph moves):"
  echo
  echo "| Capture | distinct / frames |"
  echo "|---|---|"
  while IFS=, read -r l d c; do echo "| $l | $d / $c |"; done < "$OUT/frames.csv"
  echo
  echo "- sweep seen with the panel closed: $(verdict $SWEEP_SEEN)"
  echo "- glyph still after the cap: $(verdict $CAP_SEEN)"
  echo "- panel reopened after the cap brings the sweep back: $(verdict $REOPEN_SEEN)"
  echo "- closing the panel freezes the glyph at once: $(verdict $RECLOSE_STILL)"
  echo "- glyph still after 12 rapid open/close clicks: $(verdict $RAPID_STILL)"
} > "$OUT/summary.md"
cat "$OUT/summary.md"
[ -n "${GITHUB_STEP_SUMMARY:-}" ] && cat "$OUT/summary.md" >> "$GITHUB_STEP_SUMMARY"

# proposed limits from the manual checklist, reported as warnings only
awk -v v="$IDLE_MEAN" 'BEGIN { exit !(v != "NA" && v > 2) }' && echo "::warning::idle CPU mean $IDLE_MEAN % is above 2 %"
awk -v v="$SWEEP_MEAN" 'BEGIN { exit !(v != "NA" && v > 5) }' && echo "::warning::sweep CPU mean $SWEEP_MEAN % is above 5 %"
awk -v a="$AFTER_MEAN" -v i="$IDLE_MEAN" 'BEGIN { exit !(a != "NA" && i != "NA" && a > i + 1) }' && echo "::warning::CPU after the cap ($AFTER_MEAN %) is more than 1 point above idle ($IDLE_MEAN %)"
[ "$SWEEP_SEEN" = yes ] || echo "::warning::the sweep was not observed, check shots and osascript-errors.log"

pkill -x Nimbus 2>/dev/null
if [ "$ALIVE" != yes ] || [ "$CRASHES" != 0 ]; then
  echo "::error::Nimbus died or left crash reports"
  FAIL=1
fi
exit "$FAIL"
