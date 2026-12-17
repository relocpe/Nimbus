#!/bin/sh
# dns-guard.sh against a fake networksetup: backup, apply, network change, restore, crash of the app.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
GUARD="$ROOT/macos/Payload/dns-guard.sh"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
fails=0
pass=0

FAKE="$WORK/networksetup"
cat >"$FAKE" <<'EOF'
#!/bin/sh
db="$NIMBUS_FAKE_DB"
case "$1" in
    -listallnetworkservices) printf 'An asterisk (*) denotes that a network service is disabled.\nWi-Fi\nThunderbolt Ethernet\n*Old VPN\n' ;;
    -getdnsservers)
        if [ -s "$db/$2" ]; then tr ' ' '\n' <"$db/$2"; else echo "There aren't any DNS Servers set on $2."; fi ;;
    -setdnsservers)
        svc=$2; shift 2
        if [ "$1" = Empty ]; then : >"$db/$svc"; else echo "$*" >"$db/$svc"; fi ;;
esac
EOF
chmod +x "$FAKE"

export NIMBUS_FAKE_DB="$WORK/db" NIMBUS_DNS_STATE="$WORK/state" NIMBUS_NETWORKSETUP="$FAKE" NIMBUS_DNS_PLIST="$WORK/guard.plist" NIMBUS_DNS_SELF="$GUARD" NIMBUS_DNS_TICK=0.2
mkdir -p "$NIMBUS_FAKE_DB"
echo "203.0.113.53 203.0.113.54" >"$NIMBUS_FAKE_DB/Wi-Fi"
: >"$NIMBUS_FAKE_DB/Thunderbolt Ethernet"

check() {
    if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fails=$((fails + 1)); echo "FAIL: $1: got '$2', expected '$3'"; fi
}
dns() { cat "$NIMBUS_FAKE_DB/$1"; }

sh "$GUARD" follow "on Wi-Fi" >/dev/null
check "applied" "$(dns Wi-Fi)" "127.0.0.1 ::1"
check "backup" "$(cut -f 2 "$WORK/state/backup")" "203.0.113.53 203.0.113.54"

sh "$GUARD" follow "on Wi-Fi" >/dev/null
check "second apply keeps the first backup" "$(cut -f 2 "$WORK/state/backup")" "203.0.113.53 203.0.113.54"

sh "$GUARD" follow "on Thunderbolt Ethernet" >/dev/null
check "network change restores the old service" "$(dns Wi-Fi)" "203.0.113.53 203.0.113.54"
check "network change sets the new one" "$(dns 'Thunderbolt Ethernet')" "127.0.0.1 ::1"
check "automatic DNS is backed up as Empty" "$(cut -f 2 "$WORK/state/backup")" "Empty"

sh "$GUARD" follow off >/dev/null
check "off gives automatic DNS back" "$(dns 'Thunderbolt Ethernet')" ""
check "backup gone" "$(test -e "$WORK/state/backup" && echo yes || echo no)" "no"

sh "$GUARD" follow "on Nonexistent" >/dev/null
check "unknown service is left alone" "$(test -e "$WORK/state/backup" && echo yes || echo no)" "no"

sh "$GUARD" follow "on Wi-Fi" >/dev/null
sh "$GUARD" boot >/dev/null
check "boot restores what was left" "$(dns Wi-Fi)" "203.0.113.53 203.0.113.54"

# the app dies while ours is on: the watcher puts the user's DNS back
DATA="$WORK/data"
mkdir -p "$DATA"
echo "on Wi-Fi" >"$DATA/dns-want"
sleep 30 &
app=$!
sh "$GUARD" start "$DATA" "$app" >/dev/null
sleep 1
check "watcher applied" "$(dns Wi-Fi)" "127.0.0.1 ::1"
check "boot plist written" "$(test -f "$WORK/guard.plist" && echo yes || echo no)" "yes"
echo off >"$DATA/dns-want"
sleep 1
check "watcher follows off" "$(dns Wi-Fi)" "203.0.113.53 203.0.113.54"
echo "on Wi-Fi" >"$DATA/dns-want"
sleep 1
kill "$app"
sleep 1
check "app gone, DNS restored" "$(dns Wi-Fi)" "203.0.113.53 203.0.113.54"
check "watcher exited" "$(test -e "$WORK/state/watch.pid" && echo yes || echo no)" "no"

echo "dns-guard: $pass passed, $fails failed"
[ "$fails" -eq 0 ]
