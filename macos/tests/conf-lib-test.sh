#!/bin/sh
# Checks the engine config run.sh builds. Needs only sh, sed and awk: no root, no engine.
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

# --- every shipped strategy ------------------------------------------------------------------
for FILE in "$PAYLOAD"/strategies/*.conf.in; do
    NAME=$(basename "$FILE" .conf.in)
    OUT=$(conf_assemble "$BASE" "$LISTS" "$IPSET" "$FILE" "$PAYLOAD/discord-media.conf.in")

    check "$NAME: placeholders are all filled in" "$(printf '%s\n' "$OUT" | grep -c '@')" 0
    check "$NAME: no empty lines" "$(printf '%s\n' "$OUT" | grep -c '^$')" 0

    check "$NAME: every profile line is an option" "$(printf '%s\n' "$OUT" | grep -vc '^--')" 0

    # the Discord profiles are the last two, after the strategy's own profiles
    TAIL=$(printf '%s\n' "$OUT" | /usr/bin/awk '/^--filter-tcp=443,2053,2083,2087,2096,8443$/ { on = 1 } on { print }')
    check "$NAME: Discord profiles are last" "$(printf '%s\n' "$TAIL" | grep -c '^--new$')" 1
    check "$NAME: Discord ipset is used by the last profiles" "$(printf '%s\n' "$TAIL" | grep -c 'ipset-discord.txt')" 2

    check "$NAME: Discord TCP profile is present once" "$(printf '%s\n' "$OUT" | grep -c '^--filter-tcp=443,2053,2083,2087,2096,8443$')" 1
    check "$NAME: Discord ipset used by two profiles" "$(printf '%s\n' "$OUT" | grep -c "^--ipset=\"$LISTS/ipset-discord.txt\"$")" 2

    # user excludes and the user's bypass ipset follow each other, as before
    EXCL=$(printf '%s\n' "$OUT" | grep -c 'ipset-exclude-user\.txt')
    BYP=$(printf '%s\n' "$OUT" | grep -c 'ipset-all-user\.txt')
    check "$NAME: bypass ipset follows every user exclude" "$BYP" "$EXCL"
    check "$NAME: Valve exclude follows every user exclude" "$(printf '%s\n' "$OUT" | grep -c "^--ipset-exclude=\"$LISTS/ipset-valve.txt\"$")" "$EXCL"
    check "$NAME: Discord profiles keep the exclude lists and the Valve exclude" "$(printf '%s\n' "$TAIL" | grep -c 'ipset-exclude')" 6

    # profiles are separated, never glued: a "--new" is never the first or last line, or doubled
    check "$NAME: starts with an option, not a separator" "$(printf '%s\n' "$OUT" | /usr/bin/sed -n 1p | grep -c '^--new$')" 0
    check "$NAME: ends with an option, not a separator" "$(printf '%s\n' "$OUT" | /usr/bin/tail -n 1 | grep -c '^--new$')" 0
    check "$NAME: no doubled separators" "$(printf '%s\n' "$OUT" | /usr/bin/awk '/^--new$/ { if (prev) bad++ ; prev = 1; next } { prev = 0 } END { print bad + 0 }')" 0
done

# --- a template without a trailing newline must not glue the next profile on -------------------
T=$(mktemp)
printf -- '--filter-tcp=443\n--dpi-desync=fake' > "$T"
OUT=$(conf_assemble /b /l /i "$T" "$PAYLOAD/discord-media.conf.in")
rm -f "$T"
check 'no trailing newline in the strategy' "$(printf '%s\n' "$OUT" | /usr/bin/sed -n 2p)" '--dpi-desync=fake'
check 'separator comes next' "$(printf '%s\n' "$OUT" | /usr/bin/sed -n 3p)" '--new'

# --- the shipped Discord list ------------------------------------------------------------------
LIST="$PAYLOAD/default-lists/ipset-discord.txt"
check 'Discord list has only IPv4 networks' "$(grep -vcE '^[0-9]{1,3}(\.[0-9]{1,3}){3}/[0-9]{1,2}$' "$LIST")" 0
check 'Discord list is not tiny' "$([ "$(grep -c . "$LIST")" -ge 20 ] && echo yes || echo no)" yes
grep -q '^66\.22\.' "$LIST"; ok 'Discord list has the 66.22.x voice ranges' $?
VALVE="$PAYLOAD/default-lists/ipset-valve.txt"
check 'Valve list has only IPv4 networks' "$(grep -vcE '^[0-9]{1,3}(\.[0-9]{1,3}){3}/[0-9]{1,2}$' "$VALVE")" 0
grep -q '^155\.133\.' "$VALVE"; ok 'Valve list has the 155.133.x server ranges' $?
check 'Discord and Valve lists do not overlap' "$(sort "$LIST" "$VALVE" | uniq -d | wc -l | tr -d ' ')" 0

printf '%s passed, %s failed\n' "$PASSED" "$FAILED"
[ "$FAILED" -eq 0 ]
