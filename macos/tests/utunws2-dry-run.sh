#!/bin/sh
# Runs `utunws2 --dry-run` on the config run.sh builds for every strategy, like the Windows self-test.
# Usage: utunws2-dry-run.sh [path/to/utunws2]   (default: the engine inside the built app)
set -u

HERE=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
ROOT="$HERE/../.."
ENGINE=${1:-"$ROOT/build/macos/Nimbus.app/Contents/Resources/Payload/bin/utunws2"}
PAYLOAD="$ROOT/macos/Payload"
[ -x "$ENGINE" ] || { echo "no utunws2 at $ENGINE"; exit 1; }

# shellcheck source=../Payload/conf-lib.sh
. "$PAYLOAD/conf-lib.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
BASE="$TMP/base"
LISTS="$BASE/lists"
mkdir -p "$LISTS" "$BASE/lua" "$BASE/strategies"
cp "$PAYLOAD"/lua/*.lua "$BASE/lua/"
cp "$PAYLOAD"/strategies/*.conf.in "$BASE/strategies/"
cp "$PAYLOAD"/bin/*.bin "$BASE/" 2>/dev/null || true
cp "$PAYLOAD"/default-lists/*.txt "$LISTS/"
cp "$PAYLOAD"/ipset-any.txt "$PAYLOAD"/ipset-none.txt "$BASE/"
# what run.sh copies from the user lists; empty is fine for a dry run
for NAME in list-general-user.txt list-exclude-user.txt ipset-all-user.txt ipset-exclude-user.txt; do
    [ -f "$LISTS/$NAME" ] || : >"$LISTS/$NAME"
done

FAILED=0
CHECKED=0
run_one() {
    LABEL=$1
    TEMPLATE=$2
    IPSET=$3
    YTWS=$4
    GAME_TCP=$5
    GAME_UDP=$6
    CONF="$TMP/engine.conf"
    conf_assemble "$BASE" "$LISTS" "$IPSET" "$TEMPLATE" "$YTWS" "$GAME_TCP" "$GAME_UDP" >"$CONF"
    CHECKED=$((CHECKED + 1))
    if OUT=$("$ENGINE" --dry-run "@$CONF" 2>&1); then
        printf 'ok   %s\n' "$LABEL"
    else
        FAILED=$((FAILED + 1))
        printf 'FAIL %s\n%s\n' "$LABEL" "$OUT"
    fi
}

for FILE in "$BASE"/strategies/*.conf.in; do
    NAME=$(basename "$FILE" .conf.in)
    run_one "$NAME ipset=none" "$FILE" "$BASE/ipset-none.txt" ws-disorder 12 12
    run_one "$NAME ipset=loaded" "$FILE" "$LISTS/ipset-all.txt" ws-disorder 12 12
    run_one "$NAME ipset=any" "$FILE" "$BASE/ipset-any.txt" ws-disorder 12 12
done

DEFAULT="$BASE/strategies/general-simple-fake.conf.in"
for YTWS in disabled ws-fake ws-disorder2; do
    run_one "general-simple-fake youtube-ws=$YTWS" "$DEFAULT" "$LISTS/ipset-all.txt" "$YTWS" 12 12
done
run_one "general-simple-fake game=games" "$DEFAULT" "$LISTS/ipset-all.txt" ws-disorder 3074,3075,1119,3724 3074,3075,3478-3480,3659,4379-4380,27000-27050
run_one "general-simple-fake game=wide" "$DEFAULT" "$LISTS/ipset-all.txt" ws-disorder 1024-65535 1024-65535

printf '%s configs checked, %s failed\n' "$CHECKED" "$FAILED"
[ "$FAILED" -eq 0 ]
