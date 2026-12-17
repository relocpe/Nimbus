#!/bin/sh
set -eu

DATA_ROOT=$1
BASE='/Library/Application Support/ZapretMac'
ANCHOR=com.apple/zapret-macos
TOKEN_FILE=/var/run/zapret-macos.pf-token
KEEPINIT_FILE=/var/db/zapret-macos.keepinit
ENGINE_PID=
WATCHDOG_PID=
LEAVE_ALONE_FILE=

case "$DATA_ROOT" in
    /Users/*/'Library/Application Support/ZapretMac') ;;
    *) exit 1 ;;
esac

LEAVE_ALONE_FILE="$DATA_ROOT/leave-alone"

# shellcheck source=pf-lib.sh
. "$BASE/pf-lib.sh"
# shellcheck source=conf-lib.sh
. "$BASE/conf-lib.sh"

if [ -s "$KEEPINIT_FILE" ]; then
    /usr/sbin/sysctl -w net.inet.tcp.keepinit=7000 >/dev/null
fi

clear_intercept() {
    /sbin/pfctl -a "$ANCHOR" -F all >/dev/null 2>&1 || true
}

release_pf_token() {
    if [ -s "$TOKEN_FILE" ]; then
        TOKEN=$(/bin/cat "$TOKEN_FILE" 2>/dev/null || true)
        if [ -n "$TOKEN" ]; then /sbin/pfctl -X "$TOKEN" >/dev/null 2>&1 || true; fi
        /bin/rm -f "$TOKEN_FILE"
    fi
}

cleanup() {
    trap - EXIT INT TERM HUP
    clear_intercept
    if [ -n "$WATCHDOG_PID" ]; then kill "$WATCHDOG_PID" >/dev/null 2>&1 || true; fi
    if [ -n "$ENGINE_PID" ]; then kill "$ENGINE_PID" >/dev/null 2>&1 || true; fi
    if [ -n "$WATCHDOG_PID" ]; then wait "$WATCHDOG_PID" >/dev/null 2>&1 || true; fi
    if [ -n "$ENGINE_PID" ]; then wait "$ENGINE_PID" >/dev/null 2>&1 || true; fi
    release_pf_token
}

# a signal must end the script, not just run cleanup and carry on into the loop (which would load the anchor again)
trap cleanup EXIT
trap 'exit 143' INT TERM HUP
clear_intercept
/usr/bin/pkill -9 -x utunws2 >/dev/null 2>&1 || true
/usr/bin/pkill -9 -x utunws >/dev/null 2>&1 || true
# legacy zapret1 engine from older installs

# engine.log and zapret.log only ever grow: keep the last 512 KB once they pass 1 MB.
# Both are opened for append, so rewriting in place is safe while the engine writes.
trim_log() {
    SIZE=$(/usr/bin/stat -f %z "$1" 2>/dev/null || echo 0)
    if [ "$SIZE" -gt 1048576 ]; then
        /usr/bin/tail -c 524288 "$1" >"$1.trim" 2>/dev/null && /bin/cat "$1.trim" >"$1"
        /bin/rm -f "$1.trim"
    fi
}
trim_log "$BASE/engine.log"
trim_log "$BASE/zapret.log"

# The interface and gateway the engine sends on. While a VPN owns the default route the physical one is still
# in the table as a scoped entry, so look for the first default route that is not a tunnel.
gateway_mac() {
    /usr/sbin/arp -n "$GATEWAY" 2>/dev/null | /usr/bin/awk '/ at /{print $4; exit}'
}

physical_default() {
    /usr/sbin/netstat -rn -f inet 2>/dev/null | pf_physical_default
}

PHYSICAL=$(physical_default)
if [ -z "$PHYSICAL" ]; then
    PHYSICAL=$(/sbin/route -n get default 2>/dev/null | /usr/bin/awk '/interface:/{i=$2} /gateway:/{g=$2} END{ if (i != "" && g != "") print i, g }')
fi
PHYSICAL_IFACE=${PHYSICAL% *}
GATEWAY=${PHYSICAL#* }
if [ -z "$PHYSICAL" ] || [ -z "$PHYSICAL_IFACE" ] || [ -z "$GATEWAY" ]; then exit 1; fi
/sbin/ping -c 1 -t 1 "$GATEWAY" >/dev/null 2>&1 || true
GATEWAY_MAC=$(gateway_mac)
case "$GATEWAY_MAC" in
    *:*:*:*:*:*) ;;
    *) exit 1 ;;
esac

GATEWAY6_MAC=
if /sbin/route -n get -inet6 default >/var/run/zapret-macos.route6 2>/dev/null; then
    GATEWAY6=$(/usr/bin/awk '/gateway:/{print $2; exit}' /var/run/zapret-macos.route6)
    if [ -n "$GATEWAY6" ]; then
        GATEWAY6_MAC=$(/usr/sbin/ndp -n "$GATEWAY6" 2>/dev/null | /usr/bin/awk '/ at |%/{for(i=1;i<=NF;i++) if($i ~ /^([0-9a-f]{1,2}:){5}[0-9a-f]{1,2}$/){print $i; exit}}')
    fi
fi
/bin/rm -f /var/run/zapret-macos.route6

STRATEGY=$(/usr/bin/tr -d '[:space:]' <"$DATA_ROOT/selected-strategy" 2>/dev/null || true)
if ! printf '%s\n' "$STRATEGY" | /usr/bin/grep -Eq '^general(-[a-z0-9]+)*$' || [ ! -f "$BASE/strategies/$STRATEGY.conf.in" ]; then
    STRATEGY=general-simple-fake
fi

if [ -L "$DATA_ROOT" ] || [ -L "$DATA_ROOT/lists" ] || [ ! -d "$DATA_ROOT/lists" ]; then exit 1; fi
RUNTIME_LISTS="$BASE/lists"
/bin/mkdir -p "$RUNTIME_LISTS"
for NAME in list-general.txt list-general-user.txt list-google.txt list-exclude.txt list-exclude-user.txt ipset-all.txt ipset-all-user.txt ipset-exclude.txt ipset-exclude-user.txt; do
    SOURCE_LIST="$DATA_ROOT/lists/$NAME"
    if [ -L "$SOURCE_LIST" ] || [ ! -f "$SOURCE_LIST" ]; then exit 1; fi
    /usr/bin/install -m 0644 "$SOURCE_LIST" "$RUNTIME_LISTS/$NAME"
done
# the Discord and Valve ranges ship with the app, so they are never missing or stale
for NAME in ipset-discord.txt ipset-valve.txt list-nimbus.txt; do
    /usr/bin/install -m 0644 "$BASE/default-lists/$NAME" "$RUNTIME_LISTS/$NAME"
done
/usr/sbin/chown -R root:wheel "$RUNTIME_LISTS"
/bin/chmod 755 "$RUNTIME_LISTS"

IPSET_MODE=$(/usr/bin/tr -d '[:space:]' <"$DATA_ROOT/ipset-mode" 2>/dev/null || true)
case "$IPSET_MODE" in
    loaded) IPSET="$RUNTIME_LISTS/ipset-all.txt" ;;
    any) IPSET="$BASE/ipset-any.txt" ;;
    *) IPSET="$BASE/ipset-none.txt" ;;
esac

YTWS=$(/usr/bin/tr -d '[:space:]' <"$DATA_ROOT/youtube-ws-mode" 2>/dev/null || true)
[ -z "$YTWS" ] && YTWS=ws-disorder
# game filter: off, games (known game ports) or wide (every high port), like the Windows app
GAME_MODE=$(/usr/bin/tr -d '[:space:]' <"$DATA_ROOT/game-filter" 2>/dev/null || true)
case "$GAME_MODE" in
    games) GAME_TCP=3074,3075,1119,3724; GAME_UDP=3074,3075,3478-3480,3659,4379-4380,27000-27050 ;;
    wide) GAME_TCP=1024-65535; GAME_UDP=1024-65535 ;;
    *) GAME_TCP=""; GAME_UDP="" ;;
esac
conf_assemble "$BASE" "$RUNTIME_LISTS" "$IPSET" "$BASE/strategies/$STRATEGY.conf.in" "$YTWS" "${GAME_TCP:-12}" "${GAME_UDP:-12}" > /var/run/zapret-macos.conf

export ZAPRET_IFACE="$PHYSICAL_IFACE"
export ZAPRET_GATEWAY_MAC="$GATEWAY_MAC"
export ZAPRET_GATEWAY6_MAC="$GATEWAY6_MAC"
export ZAPRET_UTUN_UNIT=51
"$BASE/bin/utunws2" @/var/run/zapret-macos.conf >>"$BASE/engine.log" 2>&1 &
ENGINE_PID=$!

I=0
while ! /sbin/ifconfig utun50 >/dev/null 2>&1; do
    I=$((I + 1))
    if ! kill -0 "$ENGINE_PID" 2>/dev/null || [ "$I" -gt 100 ]; then exit 1; fi
    sleep 0.1
done
/sbin/ifconfig utun50 10.77.0.1 10.77.0.2 netmask 255.255.255.255 up
IPV6_ON=0
case "$GATEWAY6_MAC" in
    *:*:*:*:*:*)
        if /sbin/ifconfig utun50 inet6 fd77::1 fd77::2 prefixlen 128 up; then
            IPV6_ON=1
        fi
        ;;
esac
"$BASE/watchdog.sh" $$ "$ENGINE_PID" &
WATCHDOG_PID=$!

if /sbin/pfctl -s info 2>/dev/null | /usr/bin/grep -q '^Status: Disabled'; then
    TOKEN=$(/sbin/pfctl -E 2>&1 | /usr/bin/awk '/Token :/ { print $3 }')
    if [ -n "$TOKEN" ]; then /bin/echo "$TOKEN" >"$TOKEN_FILE"; fi
fi

# Tunnel interfaces, VPN servers and the user's own list are passed untouched before anything is redirected.
# The anchor is reloaded when they change; the engine and its states are left alone (the rules keep no state).
VPN_ENDPOINTS=
LAST_RULES=
FAILED_RULES=
# with "safe": only the redirect itself, in case something in the extras keeps pf from loading the set
build_rules() {
    TUNNELS=
    MANUAL=
    if [ "${1:-}" != safe ]; then
        TUNNELS=$(/sbin/ifconfig -l 2>/dev/null | pf_tunnels)
        if [ -r "$LEAVE_ALONE_FILE" ]; then MANUAL=$(pf_valid_entries <"$LEAVE_ALONE_FILE" || true); fi
    fi
    pf_render "$PHYSICAL_IFACE" "$IPV6_ON" "$TUNNELS" "$([ "${1:-}" = safe ] || printf '%s' "$VPN_ENDPOINTS")" "$MANUAL" "$GAME_TCP" "$GAME_UDP"
}

refresh_endpoints() {
    VPN_ENDPOINTS=$({
        /usr/sbin/lsof +c 0 -nP -i -F pcPn 2>/dev/null | pf_lsof_endpoints
        /usr/sbin/netstat -rn -f inet 2>/dev/null | pf_host_routes "$GATEWAY"
    } | /usr/bin/sort -u)
}

# Returns non-zero when pf refuses the rules; a rule set that does not load must never stop the engine.
apply_rules() {
    RULES=$(build_rules "${1:-}")
    if [ "$RULES" = "$LAST_RULES" ]; then return 0; fi
    if [ "$RULES" = "$FAILED_RULES" ]; then return 1; fi
    if printf '%s\n' "$RULES" | /sbin/pfctl -a "$ANCHOR" -f - 2>/dev/null; then
        LAST_RULES=$RULES
        return 0
    fi
    FAILED_RULES=$RULES
    return 1
}

refresh_endpoints
if ! apply_rules; then
    # a stale interface name or a bad entry: redirect without the extras rather than not at all
    apply_rules safe || true
fi
# without the redirect nothing reaches the engine: fail the start instead of looking like it works
if ! /sbin/pfctl -a "$ANCHOR" -s rules 2>/dev/null | /usr/bin/grep -q 'route-to'; then
    echo "nimbus: pf did not load the redirect rules" >>"$BASE/engine.log"
    exit 1
fi

TICK=0
LOST=0
LAST_SECONDS=$(/bin/date +%s)
while kill -0 "$ENGINE_PID" 2>/dev/null; do
    # waited on, so a stop does not sit out the whole interval
    /bin/sleep 2 &
    wait $! || true
    TICK=$((TICK + 1))
    CURRENT=$(physical_default)
    if [ -z "$CURRENT" ]; then
        # the network is briefly gone, or a VPN is replacing routes: wait a few rounds before giving up
        LOST=$((LOST + 1))
        if [ "$LOST" -gt 5 ]; then exit 1; fi
        continue
    fi
    LOST=0
    if [ "$CURRENT" != "$PHYSICAL_IFACE $GATEWAY" ]; then exit 1; fi
    if [ $((TICK % 3)) -eq 1 ]; then refresh_endpoints; fi
    apply_rules || true
    # the watchdog of a previous run can flush the anchor after this one loaded it, and pf can be
    # switched off from outside; LAST_RULES would keep apply_rules from loading the same set again
    if /sbin/pfctl -s info 2>/dev/null | /usr/bin/grep -q '^Status: Disabled'; then
        TOKEN=$(/sbin/pfctl -E 2>&1 | /usr/bin/awk '/Token :/ { print $3 }')
        if [ -n "$TOKEN" ]; then /bin/echo "$TOKEN" >"$TOKEN_FILE"; fi
        echo "nimbus: pf was disabled, enabled again" >>"$BASE/engine.log"
    fi
    if ! /sbin/pfctl -a "$ANCHOR" -s rules 2>/dev/null | /usr/bin/grep -q 'route-to'; then
        echo "nimbus: pf rules are gone, loading them again" >>"$BASE/engine.log"
        LAST_RULES=
        FAILED_RULES=
        if ! apply_rules; then apply_rules safe || true; fi
    fi
    # after sleep, or on a new router that took the old one's address, the engine would keep sending
    # to a gateway MAC that is gone: check it after a wake and once a minute
    NOW_SECONDS=$(/bin/date +%s)
    if [ $((NOW_SECONDS - LAST_SECONDS)) -gt 20 ] || [ $((TICK % 30)) -eq 0 ]; then
        NOW_MAC=$(gateway_mac)
        if [ -z "$NOW_MAC" ]; then
            /sbin/ping -c 1 -t 1 "$GATEWAY" >/dev/null 2>&1 || true
            NOW_MAC=$(gateway_mac)
        fi
        case "$NOW_MAC" in
            *:*:*:*:*:*)
                if [ "$NOW_MAC" != "$GATEWAY_MAC" ]; then
                    echo "nimbus: gateway MAC changed, restarting" >>"$BASE/engine.log"
                    exit 1
                fi
                ;;
        esac
    fi
    LAST_SECONDS=$NOW_SECONDS
    if [ $((TICK % 300)) -eq 0 ]; then trim_log "$BASE/engine.log"; fi
done
exit 1
