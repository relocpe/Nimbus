#!/bin/sh
# test-strategies.sh on fake dig/curl: a host whose addresses do not answer stays in the IP table and in the score.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SCRIPT="$ROOT/macos/Payload/test-strategies.sh"
WORK=$(mktemp -d)
DATA="/Users/nimbus-ci-test/Library/Application Support/ZapretMac"
fails=0

cleanup() {
    sudo rm -rf /Users/nimbus-ci-test
    [ -d /Users ] && [ -z "$(ls -A /Users 2>/dev/null)" ] && sudo rmdir /Users
    rm -rf "$WORK"
}
trap cleanup EXIT

sudo mkdir -p "$DATA"
sudo chown -R "$(id -u):$(id -g)" /Users/nimbus-ci-test

# fake dig and curl in place of the absolute paths
sed -e "s#/usr/bin/dig#$WORK/dig#g" -e "s#/usr/bin/curl#$WORK/curl#g" \
    -e "s#/usr/bin/pgrep#$WORK/pgrep#g" -e "s#/sbin/ifconfig#$WORK/ifconfig#g" -e "s#/sbin/pfctl#$WORK/pfctl#g" \
    -e "s#/sbin/ping#/bin/true#g" "$SCRIPT" >"$WORK/test-strategies.sh"

# a pretend engine that is always up, so strategies get scored
printf '#!/bin/sh\necho $$ $RANDOM\n' >"$WORK/pgrep"
printf '#!/bin/sh\nexit 0\n' >"$WORK/ifconfig"
printf '#!/bin/sh\necho "Status: Enabled"\necho "route-to utun50"\n' >"$WORK/pfctl"
chmod +x "$WORK/pgrep" "$WORK/ifconfig" "$WORK/pfctl"

cat >"$WORK/dig" <<'EOF'
#!/bin/sh
for a in "$@"; do host=$a; done
case "$host" in
    A|+time=*|+tries=*|+short|@*) ;;
esac
# the host is the last argument that is not an option or a server
for a in "$@"; do case "$a" in +*|@*|A) ;; *) host=$a ;; esac; done
case "$host" in
    www.youtube.com|youtu.be) echo 203.0.113.10 ;;
    i.ytimg.com|www.gstatic.com) echo 203.0.113.20 ;;
    *) echo 203.0.113.30 ;;
esac
EOF

cat >"$WORK/curl" <<'EOF'
#!/bin/sh
host=''; resolve=''; write=''
prev=''
for a in "$@"; do
    [ "$prev" = --resolve ] && resolve=$a
    [ "$prev" = -w ] && write=$a
    prev=$a
done
for a in "$@"; do case "$a" in https://*) host=${a#https://}; host=${host%/} ;; http://*) host=${a#http://}; host=${host%/} ;; esac; done
dead=0
case "$resolve" in *203.0.113.10) case "$host" in www.youtube.com|youtu.be) dead=1 ;; esac ;; esac
if [ "$dead" -eq 1 ]; then
    [ -n "$write" ] && printf '0\t000\t0'
    exit 28
fi
if [ -n "$write" ]; then
    case "$write" in *time_connect*) printf '0.010\t200\t0.020' ;; *) printf '200\t0.020' ;; esac
fi
exit 0
EOF
chmod +x "$WORK/dig" "$WORK/curl"

mkdir -p "$WORK/source"
: >"$WORK/source/stop.sh"
printf '#!/bin/sh\nexit 0\n' >"$WORK/source/install.sh"
printf 'general\tgeneral\n' >"$WORK/source/strategies.tsv"
printf 'full\n' >"$DATA/strategy-test-mode"

sh "$WORK/test-strategies.sh" "$WORK/source" "$DATA" "$(id -u)" "$(id -g)" >/dev/null 2>&1

REPORT="$DATA/strategy-test.txt"
echo "--- report"; cat "$REPORT" 2>/dev/null; echo "---"

expect() {
    if grep -Eq "$1" "$REPORT"; then echo "ok: $2"; else echo "FAIL: $2"; fails=$((fails + 1)); fi
}
reject() {
    if grep -Eq "$1" "$REPORT"; then echo "FAIL: $2"; fails=$((fails + 1)); else echo "ok: $2"; fi
}

expect '^www\.youtube\.com +203\.0\.113\.10 +нет ответа' "unreachable youtube stays in the IP table"
expect '^youtu\.be +203\.0\.113\.10 +нет ответа' "unreachable youtu.be stays in the IP table"
expect '^i\.ytimg\.com +203\.0\.113\.20 +ok' "reachable host still ok"
reject '^www\.youtube\.com +-$' "youtube is not shown as skipped"
# 9 targets, 4 checks each when TLS 1.3 is on, 3 otherwise: the denominator counts youtube too
if grep -q '^TLS1.3: yes' "$REPORT"; then expect '^general +[0-9]+/36 ' "score denominator counts all 9 hosts"; else expect '^general +[0-9]+/27 ' "score denominator counts all 9 hosts"; fi

if [ -e "$DATA/strategy-test-restore" ]; then echo "FAIL: restore marker left behind"; fails=$((fails + 1)); else echo "ok: restore marker cleaned up"; fi
[ "$fails" -eq 0 ] && echo "strategy-test: all passed"
exit "$fails"
