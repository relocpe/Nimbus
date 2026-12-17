#!/bin/sh
# tools/nimbus-overrides.sh keeps our changes on top of Flowseal: nothing to do on the shipped strategies,
# and it puts list-google back into Domain Quic and the Youtube profile back when a sync drops them.
set -u

HERE=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
ROOT="$HERE/../.."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
FAILED=0
PASSED=0

check() {
    if [ "$2" = "$3" ]; then
        PASSED=$((PASSED + 1))
    else
        FAILED=$((FAILED + 1))
        printf 'FAIL %s: expected %s, got %s\n' "$1" "$3" "$2"
    fi
}

quic_google() {
    awk '/^--name="Domain Quic"/ { q = 1; next } /^--new/ { q = 0 } q && /list-google\.txt/' "$1" | grep -c .
}

tcp_google() {
    awk '/^--name="(Youtube|Domain TLS)"/ { q = 1; next } /^--new/ { q = 0 } q && /list-google\.txt/' "$1" | grep -c .
}

cp "$ROOT"/macos/Payload/strategies/*.conf.in "$TMP/"
sh "$ROOT/tools/nimbus-overrides.sh" "$TMP"/*.conf.in
for FILE in "$ROOT"/macos/Payload/strategies/*.conf.in; do
    NAME=$(basename "$FILE")
    check "$NAME: shipped file already has the overrides" "$(cmp -s "$FILE" "$TMP/$NAME" && echo same || echo changed)" same
done

# what a plain Flowseal sync gives: no list-google in Domain Quic, no Youtube profile
for FILE in "$TMP"/*.conf.in; do
    NAME=$(basename "$FILE")
    awk '
        /^--name="Domain Quic"/ { q = 1 }
        /^--name="Youtube"/ { y = 1 }
        /^--new/ { if (y) { y = 0; skip_blank = 1; next } q = 0 }
        q && /list-google\.txt/ { next }
        y { next }
        skip_blank && /^$/ { skip_blank = 0; next }
        { skip_blank = 0; print }
    ' "$FILE" >"$FILE.flow"
    check "$NAME: stripped copy lost list-google in QUIC" "$(quic_google "$FILE.flow")" 0
    sh "$ROOT/tools/nimbus-overrides.sh" "$FILE.flow"
    check "$NAME: Domain Quic gets list-google back" "$(quic_google "$FILE.flow")" 1
    GOOGLE_TCP=$(tcp_google "$FILE.flow")
    check "$NAME: Google over TCP is covered" "$([ "$GOOGLE_TCP" -ge 1 ] && echo yes || echo no)" yes
    sh "$ROOT/tools/nimbus-overrides.sh" "$FILE.flow"
    cp "$FILE.flow" "$FILE.again"
    sh "$ROOT/tools/nimbus-overrides.sh" "$FILE.again"
    check "$NAME: second run changes nothing" "$(cmp -s "$FILE.flow" "$FILE.again" && echo same || echo changed)" same
done

printf '%s passed, %s failed\n' "$PASSED" "$FAILED"
[ "$FAILED" -eq 0 ]
