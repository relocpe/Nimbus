#!/bin/sh
# Checks zapret2 engine config run.sh builds. Needs only sh, sed and awk.
set -u

HERE=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
PAYLOAD="$HERE/../Payload"
# shellcheck source=../Payload/conf-lib.sh
. "$PAYLOAD/conf-lib.sh"

FAILED=0
PASSED=0

ok() {
    if [ "$2" = 0 ]; then
        PASSED=$((PASSED + 1))
    else
        FAILED=$((FAILED + 1))
        printf 'FAIL %s\n' "$1"
    fi
}

check() {
    if [ "$2" = "$3" ]; then
        PASSED=$((PASSED + 1))
    else
        FAILED=$((FAILED + 1))
        printf 'FAIL %s\n--- expected\n%s\n--- got\n%s\n' "$1" "$3" "$2"
    fi
}

BASE='/Library/Application Support/ZapretMac'
LISTS="$BASE/lists"
IPSET="$LISTS/ipset-all.txt"

for FILE in "$PAYLOAD"/strategies/*.conf.in; do
    NAME=$(basename "$FILE" .conf.in)
    OUT=$(conf_assemble "$BASE" "$LISTS" "$IPSET" "$FILE" ws-disorder)

    check "$NAME: no unfilled placeholders" "$(printf '%s\n' "$OUT" | grep -v 'lua-init=@' | grep -cE '@BASE@|@LISTS@|@LUA@|@IPSET@|@YOUTUBE')" 0
    check "$NAME: every profile line is an option" "$(printf '%s\n' "$OUT" | grep -v '^[[:space:]]*$' | grep -vc '^--')" 0
    LUA_N=$(printf '%s\n' "$OUT" | grep -c 'lua-init')
    LUA_RC=1
    [ "$LUA_N" -ge 3 ] && LUA_RC=0
    ok "$NAME: lua init is present ($LUA_N)" "$LUA_RC"
    check "$NAME: Discord Voice profile" "$(printf '%s\n' "$OUT" | grep -c '^--name="Discord Voice"$')" 1
    check "$NAME: Discord Media profile" "$(printf '%s\n' "$OUT" | grep -c '^--name="Discord Media"$')" 1
    # youtube.com and the other Google domains are only in list-google; QUIC to them needs it too
    QUIC_GOOGLE=$(printf '%s\n' "$OUT" | awk '/^--name="Domain Quic"/ { q = 1; next } /^--new$/ { q = 0 } q && /list-google\.txt/' | grep -c .)
    check "$NAME: Domain Quic uses the Google hostlist" "$QUIC_GOOGLE" 1
    GOOGLE_TCP=$(printf '%s\n' "$OUT" | awk '/^--name="(Youtube|Domain TLS)"/ { q = 1; next } /^--new$/ { q = 0 } q && /list-google\.txt/' | grep -c .)
    GOOGLE_TCP_RC=1
    [ "$GOOGLE_TCP" -ge 1 ] && GOOGLE_TCP_RC=0
    ok "$NAME: Google domains over TCP have a profile" "$GOOGLE_TCP_RC"
    YT=$(printf '%s\n' "$OUT" | grep -c '^--name="Youtube"$')
    if [ "$YT" = 1 ]; then
        check "$NAME: Youtube profile is TCP 443 on list-google" "$(printf '%s\n' "$OUT" | awk '/^--name="Youtube"$/ { q = 1; next } /^--new$/ { q = 0 } q && (/^--filter-tcp=443$/ || /list-google\.txt/)' | grep -c .)" 2
    fi
    check "$NAME: list-nimbus comes right after every user hostlist" "$(printf '%s\n' "$OUT" | awk '/list-general-user\.txt"?$/ { getline nxt; if (nxt !~ /list-nimbus\.txt"?$/) bad++ } END { print bad + 0 }')" 0
    check "$NAME: Telegram and DoH hosts follow every user hostlist" "$(printf '%s\n' "$OUT" | grep -c "^--hostlist=\"$LISTS/list-nimbus.txt\"$")" "$(printf '%s\n' "$OUT" | grep -c 'list-general-user\.txt')"
    TLS_NIMBUS=$(printf '%s\n' "$OUT" | awk '/^--name="Domain TLS"$/ { q = 1; next } /^--new$/ { q = 0 } q && /list-nimbus\.txt/' | grep -c .)
    check "$NAME: Domain TLS covers Telegram WS and DoH" "$TLS_NIMBUS" 1
    check "$NAME: Googlevideo WS profile injected" "$(printf '%s\n' "$OUT" | grep -c 'GooglevideoWS')" 1

    EXCL=$(printf '%s\n' "$OUT" | grep -c 'ipset-exclude-user\.txt')
    BYP=$(printf '%s\n' "$OUT" | grep -c 'ipset-all-user\.txt')
    MAIN=$(printf '%s\n' "$OUT" | grep -c "^--ipset=\"$IPSET\"$")
    check "$NAME: bypass ipset follows every main ipset" "$BYP" "$MAIN"
    check "$NAME: no ipset include in template i" "$(printf '%s\n' "$OUT" | awk '/^--template=i$/ { t = 1; next } /^--new$/ { t = 0 } t && /^--ipset=/' | grep -c .)" 0
    check "$NAME: Valve exclude follows every user exclude" "$(printf '%s\n' "$OUT" | grep -c "^--ipset-exclude=\"$LISTS/ipset-valve.txt\"$")" "$EXCL"

    check "$NAME: starts with an option, not a separator" "$(printf '%s\n' "$OUT" | /usr/bin/sed -n 1p | grep -c '^--new$')" 0
    check "$NAME: ends with an option, not a separator" "$(printf '%s\n' "$OUT" | /usr/bin/tail -n 1 | grep -c '^--new$')" 0
done

OUT=$(conf_assemble "$BASE" "$LISTS" "$IPSET" "$PAYLOAD/strategies/general-simple-fake.conf.in" disabled)
check 'YouTube WS can be disabled' "$(printf '%s\n' "$OUT" | grep -c 'GooglevideoWS')" 0
check 'YouTube WS off does not load wssize scripts' "$(printf '%s\n' "$OUT" | grep -c 'wssize-retry.lua')" 0

OUT_WS=$(conf_assemble "$BASE" "$LISTS" "$IPSET" "$PAYLOAD/strategies/general-simple-fake.conf.in" ws-disorder)
check 'YouTube WS loads wssize retry' "$(printf '%s\n' "$OUT_WS" | grep -c 'wssize-retry.lua')" 1
check 'YouTube WS loads wssize compensate' "$(printf '%s\n' "$OUT_WS" | grep -c 'wssize-compensate.lua')" 1

IPSET_NONE="$BASE/ipset-none.txt"
OUT_NONE=$(conf_assemble "$BASE" "$LISTS" "$IPSET_NONE" "$PAYLOAD/strategies/general-simple-fake.conf.in" ws-disorder)
check 'ipset-none: unquoted --ipset paths with spaces' "$(printf '%s\n' "$OUT_NONE" | grep -cE '^--ipset=/[^"]*[[:space:]]')" 0
N_IPSET=$(printf '%s\n' "$OUT_NONE" | grep -c '^--ipset=')
check 'ipset-none: every --ipset path is quoted' "$(printf '%s\n' "$OUT_NONE" | grep -cE '^--ipset="')" "$N_IPSET"

LIST="$PAYLOAD/default-lists/ipset-discord.txt"
check 'Discord list is not tiny' "$([ "$(grep -c . "$LIST")" -ge 20 ] && echo yes || echo no)" yes
VALVE="$PAYLOAD/default-lists/ipset-valve.txt"
VALVE_RC=1
grep -q '^155\.133\.' "$VALVE" && VALVE_RC=0
ok 'Valve list has the 155.133.x server ranges' "$VALVE_RC"

OUT_GAME=$(conf_assemble "$BASE" "$LISTS" "$IPSET" "$PAYLOAD/strategies/general-alt2.conf.in" ws-disorder 3074,3075 27000-27050)
check 'game filter tcp ports' "$(printf '%s\n' "$OUT_GAME" | grep -c '^--filter-tcp=3074,3075$')" 1
check 'game filter udp ports' "$(printf '%s\n' "$OUT_GAME" | grep -c '^--filter-udp=27000-27050$')" 1
check 'game tcp profile has main and user ipset' "$(printf '%s\n' "$OUT_GAME" | awk '/^--filter-tcp=3074,3075$/ { g = 1; next } /^--new$/ { g = 0 } g && /^--ipset=/' | tr '\n' ' ')" "--ipset=\"$IPSET\" --ipset=\"$LISTS/ipset-all-user.txt\" "
check 'game filter off by default' "$(printf '%s\n' "$OUT_WS" | grep -c '^--filter-tcp=3074')" 0

printf '%s passed, %s failed\n' "$PASSED" "$FAILED"
[ "$FAILED" -eq 0 ]