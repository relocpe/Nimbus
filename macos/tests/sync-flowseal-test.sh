#!/bin/sh
# Runs tools/sync-flowseal-zapret2.sh against a saved copy of Flowseal 2.0.0 (macos/tests/fixtures)
# in a temporary copy of the repo, without network, and checks that our changes survive the sync:
# list-google in Domain Quic, the Youtube profile, Discord Media in ALT5 and the gettid guard in zapret-lib.lua.
set -u

HERE=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
ROOT="$HERE/../.."
FIXTURE="$HERE/fixtures/flowseal-2.0.0"
[ -d "$FIXTURE" ] || { echo "no fixture at $FIXTURE"; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
FAILED=0
PASSED=0

check() {
    if [ "$2" = "$3" ]; then
        PASSED=$((PASSED + 1))
    else
        FAILED=$((FAILED + 1))
        printf 'FAIL %s: expected [%s], got [%s]\n' "$1" "$3" "$2"
    fi
}

REPO="$TMP/repo"
mkdir -p "$REPO"
(cd "$ROOT" && git ls-files -z -co --exclude-standard | xargs -0 -I{} sh -c 'mkdir -p "$2/$(dirname "$1")" && cp "$1" "$2/$1"' _ {} "$REPO")

# git clone copies the fixture instead of downloading Flowseal
mkdir -p "$TMP/shim"
cat >"$TMP/shim/git" <<EOF
#!/bin/sh
if [ "\$1" = clone ]; then
    for a in "\$@"; do dest=\$a; done
    cp -R "$FIXTURE" "\$dest"
    exit 0
fi
exec "$(command -v git)" "\$@"
EOF
chmod +x "$TMP/shim/git"

SYNC_OUT=$(cd "$REPO" && PATH="$TMP/shim:$PATH" sh tools/sync-flowseal-zapret2.sh 2>&1)
SYNC_RC=$?
printf '%s\n' "$SYNC_OUT"
check 'sync exits cleanly' "$SYNC_RC" 0

PAYLOAD="$REPO/macos/Payload"
check 'sync keeps 24 strategies' "$(grep -c . "$PAYLOAD/strategies.tsv")" 24

if (cd "$REPO" && sh macos/tests/conf-lib-test.sh >"$TMP/conf" 2>&1); then
    PASSED=$((PASSED + 1))
else
    FAILED=$((FAILED + 1))
    printf 'FAIL invariants after sync\n'
    cat "$TMP/conf"
fi

if (cd "$REPO" && sh macos/tests/strategy-bundle-test.sh >"$TMP/bundle" 2>&1); then
    PASSED=$((PASSED + 1))
else
    FAILED=$((FAILED + 1))
    printf 'FAIL bundle checks after sync\n'
    grep FAIL "$TMP/bundle"
fi

for FILE in "$PAYLOAD"/strategies/*.conf.in; do
    NAME=$(basename "$FILE")
    QUIC=$(awk '/^--name="Domain Quic"/ { q = 1; next } /^--new/ { q = 0 } q && /list-google\.txt/' "$FILE" | grep -c .)
    check "$NAME: list-google in Domain Quic after sync" "$QUIC" 1
done
check 'ALT5 keeps Discord Media after sync' "$(grep -c '^--name="Discord Media"' "$PAYLOAD/strategies/general-alt5.conf.in")" 1
check 'zapret-lib.lua keeps the gettid guard' "$(grep -c 'gettid() or 0' "$PAYLOAD/lua/zapret-lib.lua")" 1

CR=0
for FILE in "$PAYLOAD"/strategies/*.conf.in "$PAYLOAD"/lua/*.lua "$PAYLOAD"/default-lists/*.txt "$PAYLOAD/strategies.tsv"; do
    N=$(tr -cd '\r' <"$FILE" | wc -c | tr -d ' ')
    CR=$((CR + N))
done
check 'sync writes LF, not CRLF' "$CR" 0

check 'sync keeps list-nimbus' "$(cmp -s "$ROOT/macos/Payload/default-lists/list-nimbus.txt" "$PAYLOAD/default-lists/list-nimbus.txt" && echo same || echo changed)" same
check 'sync keeps user lists' "$(cmp -s "$ROOT/macos/Payload/default-lists/list-general-user.txt" "$PAYLOAD/default-lists/list-general-user.txt" && echo same || echo changed)" same
WINBIN=0
for F in "$PAYLOAD"/bin/*.exe "$PAYLOAD"/bin/*.dll "$PAYLOAD"/bin/*.sys; do
    [ -e "$F" ] && WINBIN=$((WINBIN + 1))
done
check 'sync does not bring Windows binaries' "$WINBIN" 0

# a second sync changes nothing
(cd "$REPO" && PATH="$TMP/shim:$PATH" sh tools/sync-flowseal-zapret2.sh >/dev/null 2>&1)
AGAIN=$?
check 'second sync exits cleanly' "$AGAIN" 0

printf '%s passed, %s failed\n' "$PASSED" "$FAILED"
[ "$FAILED" -eq 0 ]
