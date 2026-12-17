#!/bin/sh
# Runs run.sh's start-up on the box with stubbed macOS commands, up to the engine and the pf rules,
# then stops it. Catches a start that dies before the engine (a helper used before it is defined, say).
# Usage: sh macos/tests/run-sh-test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PAYLOAD="$HERE/../Payload"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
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
echo loaded > "$DATA/ipset-mode"

sed -i "s#/Users/\*/'Library/Application Support/ZapretMac') ;;#*/'Library/Application Support/ZapretMac') ;;#; s#BASE='/Library/Application Support/ZapretMac'#BASE='$BASE'#; s#/var/run/#$T/var/run/#g; s#/var/db/#$T/var/run/#g" "$BASE/run.sh"
sed -i "s#/var/run/#$T/var/run/#g" "$BASE/watchdog.sh"
for tool in /sbin/pfctl /sbin/route /sbin/ping /sbin/ifconfig /usr/sbin/netstat /usr/sbin/arp /usr/sbin/ndp /usr/sbin/sysctl /usr/sbin/chown /usr/sbin/lsof /usr/bin/pkill /usr/bin/stat /usr/bin/install; do
    name=$(basename "$tool")
    sed -i "s#$tool#$BIN/$name#g" "$BASE/run.sh" "$BASE/watchdog.sh"
done

stub() { printf '#!/bin/sh\n%s\n' "$2" > "$BIN/$1"; chmod 755 "$BIN/$1"; }
stub pfctl 'case "$*" in
  *"-s info"*) echo "Status: Enabled";;
  *"-s rules"*|*"-sr"*) cat "'"$T"'/anchor" 2>/dev/null;;
  *"-f -"*) cat > "'"$T"'/anchor";;
esac
exit 0'
stub netstat 'cat <<EOF
Routing tables
Internet:
Destination        Gateway            Flags               Netif Expire
default            203.0.113.1        UGScg                 en0
EOF'
stub route 'echo "   route to: default"; echo "    gateway: 203.0.113.1"; echo "  interface: en0"'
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
if [ "${1:-}" = -l ]; then echo "lo0 en0"; exit 0; fi
exit 0'

cat > "$BASE/bin/utunws2" <<EOF
#!/bin/sh
echo started >> "$T/engine-args"
touch "$T/utun50"
sleep 6
EOF
chmod 755 "$BASE/bin/utunws2"

grep -n "Application Support/ZapretMac') ;;" "$BASE/run.sh" | head -1
/bin/sh "$BASE/run.sh" "$DATA" > "$T/out" 2>&1 &
PID=$!
I=0
while [ $I -lt 100 ]; do
    if grep -q 'route-to' "$T/anchor" 2>/dev/null; then break; fi
    kill -0 $PID 2>/dev/null || break
    I=$((I + 1)); sleep 0.1
done
FAIL=0
if grep -q 'command not found' "$T/out" "$BASE/engine.log" 2>/dev/null; then echo "FAIL: command not found"; FAIL=1; fi
if [ -f "$T/engine-args" ]; then echo "ok: engine started"; else echo "FAIL: engine not started"; FAIL=1; fi
if grep -q 'route-to' "$T/anchor" 2>/dev/null; then echo "ok: pf rules loaded"; else echo "FAIL: no pf rules"; FAIL=1; fi
kill $PID 2>/dev/null
wait $PID 2>/dev/null
pkill -f "$BASE/bin/utunws2" 2>/dev/null
if [ $FAIL -ne 0 ]; then
    echo "--- output"; cat "$T/out"; echo "--- engine.log"; cat "$BASE/engine.log" 2>/dev/null
    echo "run-sh: failed"
    exit 1
fi
echo "run-sh: passed"
