#!/bin/sh
# Kills run.sh with SIGKILL so its watchdog stays behind, starts run.sh again and checks that the
# rules the old watchdog flushes afterwards come back. Also checks the strategy test waits for them.
# Usage: sh macos/tests/pf-reload-test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PAYLOAD="$HERE/../Payload"
T=$(mktemp -d)
trap 'rm -rf "$T"; pkill -f "$T/base" 2>/dev/null' EXIT
BASE="$T/base"
DATA="$T/Users/tester/Library/Application Support/ZapretMac"
BIN="$T/bin"
mkdir -p "$BASE/bin" "$BASE/lists" "$BASE/strategies" "$BASE/default-lists" "$DATA/lists" "$BIN" "$T/var/run"

for f in run.sh pf-lib.sh conf-lib.sh watchdog.sh; do cp "$PAYLOAD/$f" "$BASE/$f"; done
cp -R "$PAYLOAD/lua" "$BASE/lua" 2>/dev/null || true
cp "$PAYLOAD"/strategies/* "$BASE/strategies/"
cp "$PAYLOAD"/default-lists/* "$BASE/default-lists/"
cp "$PAYLOAD/ipset-none.txt" "$PAYLOAD/ipset-any.txt" "$BASE/"
for n in list-general.txt list-general-user.txt list-google.txt list-exclude.txt list-exclude-user.txt ipset-all.txt ipset-all-user.txt ipset-exclude.txt ipset-exclude-user.txt; do
    : > "$DATA/lists/$n"
done
echo general-simple-fake > "$DATA/selected-strategy"
echo any > "$DATA/ipset-mode"

sedi() { expr=$1; shift; perl -pi -e "$expr" "$@"; }
sedi "s#^    /Users/\*/#    */#; s#BASE='/Library/Application Support/ZapretMac'#BASE='$BASE'#; s#/var/run/#$T/var/run/#g; s#/var/db/#$T/var/run/#g" "$BASE/run.sh"
sedi "s#/var/run/#$T/var/run/#g" "$BASE/watchdog.sh"
for tool in /sbin/pfctl /sbin/route /sbin/ping /sbin/ifconfig /usr/sbin/netstat /usr/sbin/arp /usr/sbin/ndp /usr/sbin/sysctl /usr/sbin/chown /usr/sbin/lsof /usr/bin/pkill /usr/bin/stat /usr/bin/install; do
    sedi "s#$tool#$BIN/$(basename "$tool")#g" "$BASE/run.sh" "$BASE/watchdog.sh"
done

stub() { printf '#!/bin/sh\n%s\n' "$2" > "$BIN/$1"; chmod 755 "$BIN/$1"; }
stub pfctl 'case "$*" in
  *"-s info"*) echo "Status: Enabled";;
  *"-s rules"*|*"-sr"*) cat "'"$T"'/anchor" 2>/dev/null;;
  *"-f -"*) cat > "'"$T"'/anchor";;
  *"-F all"*) : > "'"$T"'/anchor";;
esac
exit 0'
stub netstat 'printf "Routing tables\nInternet:\nDestination Gateway Flags Netif Expire\ndefault 203.0.113.1 UGScg en0\n"'
stub route 'echo "  interface: en0"; echo "  gateway: 203.0.113.1"'
stub ping 'exit 0'
stub arp 'echo "? (203.0.113.1) at a4:2b:b0:11:22:33 on en0 ifscope [ethernet]"'
stub ndp 'exit 1'
stub sysctl 'exit 0'
stub chown 'exit 0'
stub lsof 'exit 0'
stub pkill 'exit 0'
stub stat 'case "$2" in %z) wc -c < "$3" | tr -d " ";; *) echo 0;; esac'
stub install 'while [ $# -gt 2 ]; do shift; done; cp "$1" "$2"'
stub ifconfig 'if [ "${1:-}" = utun50 ]; then [ -f "'"$T"'/utun50" ] && exit 0 || exit 1; fi
if [ "${1:-}" = -l ]; then echo "lo0 en0"; fi
exit 0'

cat > "$BASE/bin/utunws2" <<EOF
#!/bin/sh
touch "$T/utun50"
exec sleep 300
EOF
chmod 755 "$BASE/bin/utunws2"

loaded() { grep -q route-to "$T/anchor" 2>/dev/null; }
waitloaded() { i=0; while [ $i -lt 100 ]; do loaded && return 0; i=$((i + 1)); sleep 0.1; done; return 1; }

/bin/sh "$BASE/run.sh" "$DATA" >"$T/out1" 2>&1 &
P1=$!
waitloaded || { echo "FAIL: first run did not load rules"; exit 1; }
sleep 1.5
kill -9 $P1
pkill -9 -f "$BASE/bin/utunws2" 2>/dev/null
sleep 0.3
/bin/sh "$BASE/run.sh" "$DATA" >"$T/out2" 2>&1 &
P2=$!
waitloaded || { echo "FAIL: second run did not load rules"; exit 1; }
# whatever the old watchdog did by now, flush the anchor once more and see run.sh put the rules back
sleep 1
: > "$T/anchor"
sleep 6
FAIL=0
if loaded; then echo "ok: rules back after the old watchdog flushed them"; else echo "FAIL: anchor still empty"; FAIL=1; fi
if grep -q 'pf rules are gone' "$BASE/engine.log" 2>/dev/null; then echo "ok: reload logged"; else echo "FAIL: no reload in engine.log"; FAIL=1; fi
kill $P2 2>/dev/null
sleep 0.5
pkill -f "$BASE/bin/utunws2" 2>/dev/null
pkill -f "$BASE/watchdog.sh" 2>/dev/null

if grep -q 'wait_for_rules' "$PAYLOAD/test-strategies.sh" && grep -q 'wait_for_engine "$OLD_PID" || return 1' "$PAYLOAD/test-strategies.sh"; then
    echo "ok: strategy test waits for the rules"
else
    echo "FAIL: strategy test does not wait for the rules"; FAIL=1
fi
[ $FAIL -eq 0 ] && echo "pf-reload: passed" || { echo "pf-reload: failed"; exit 1; }
