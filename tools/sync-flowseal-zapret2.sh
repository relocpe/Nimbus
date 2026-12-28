#!/bin/sh
# Sync Flowseal zapret-discord-youtube (zapret2 strategies) into macos/Payload.
set -eu
ROOT=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd)
FLOWSEAL_REF="${FLOWSEAL_REF:-2.0.0}"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "Cloning Flowseal ($FLOWSEAL_REF)..."
git clone --depth 1 --branch "$FLOWSEAL_REF" https://github.com/Flowseal/zapret-discord-youtube.git "$TMP/flow"

PAYLOAD="$ROOT/macos/Payload"
/bin/mkdir -p "$PAYLOAD/lua" "$PAYLOAD/strategies" "$PAYLOAD/bin"

echo "Copying lua/ and bin/..."
/usr/bin/ditto "$TMP/flow/lua" "$PAYLOAD/lua"
/usr/bin/ditto "$TMP/flow/bin" "$PAYLOAD/bin"
# winws2 and WinDivert come from the zapret2 release (windows/build.ps1), not from Flowseal
/bin/rm -f "$PAYLOAD"/bin/*.exe "$PAYLOAD"/bin/*.dll "$PAYLOAD"/bin/*.sys

echo "Updating default lists from Flowseal lists/..."
for f in list-general.txt list-google.txt list-exclude.txt ipset-all.txt ipset-exclude.txt; do
    /bin/cp "$TMP/flow/lists/$f" "$PAYLOAD/default-lists/$f"
done

bat_to_id() {
    name=$1
    case "$name" in
        general.bat) printf '%s\n' general ;;
        general\ \(SIMPLE\ FAKE\).bat) printf '%s\n' general-simple-fake ;;
        general\ \(SIMPLE\ FAKE\ ALT\).bat) printf '%s\n' general-simple-fake-alt ;;
        general\ \(SIMPLE\ FAKE\ ALT2\).bat) printf '%s\n' general-simple-fake-alt2 ;;
        general\ \(FAKE\ TLS\ AUTO\).bat) printf '%s\n' general-fake-tls-auto ;;
        general\ \(FAKE\ TLS\ AUTO\ ALT\).bat) printf '%s\n' general-fake-tls-auto-alt ;;
        general\ \(FAKE\ TLS\ AUTO\ ALT2\).bat) printf '%s\n' general-fake-tls-auto-alt2 ;;
        general\ \(FAKE\ TLS\ AUTO\ ALT3\).bat) printf '%s\n' general-fake-tls-auto-alt3 ;;
        general\ \(FAKE\ TLS\ AUTO\ ALT4\).bat) printf '%s\n' general-fake-tls-auto-alt4 ;;
        general\ \(EXP\).bat) printf '%s\n' general-exp ;;
        general\ \(ALT\).bat) printf '%s\n' general-alt ;;
        general\ \(ALT2\).bat) printf '%s\n' general-alt2 ;;
        general\ \(ALT3\).bat) printf '%s\n' general-alt3 ;;
        general\ \(ALT4\).bat) printf '%s\n' general-alt4 ;;
        general\ \(ALT5\).bat) printf '%s\n' general-alt5 ;;
        general\ \(ALT6\).bat) printf '%s\n' general-alt6 ;;
        general\ \(ALT7\).bat) printf '%s\n' general-alt7 ;;
        general\ \(ALT8\).bat) printf '%s\n' general-alt8 ;;
        general\ \(ALT9\).bat) printf '%s\n' general-alt9 ;;
        general\ \(ALT10\).bat) printf '%s\n' general-alt10 ;;
        general\ \(ALT11\).bat) printf '%s\n' general-alt11 ;;
        general\ \(ALT12\).bat) printf '%s\n' general-alt12 ;;
        general\ \(ALT13\).bat) printf '%s\n' general-alt13 ;;
        general\ \(ALT14\).bat) printf '%s\n' general-alt14 ;;
        *) return 1 ;;
    esac
}

display_name() {
    base=$(basename "$1" .bat)
    printf '%s\n' "$base"
}

TSV="$PAYLOAD/strategies.tsv"
: >"$TSV"

echo "Converting strategy .bat → .conf.in..."
for bat in "$TMP/flow"/general*.bat; do
    [ -f "$bat" ] || continue
    fname=$(basename "$bat")
    id=$(bat_to_id "$fname") || continue
    out="$PAYLOAD/strategies/$id.conf.in"
    display=$(display_name "$bat")

    awk '
        BEGIN { in_args=0 }
        /^start "zapret:/ { in_args=1; next }
        in_args==0 { next }
        /^start / { next }
        /^cd / { next }
        /^call / { next }
        /^echo/ { next }
        /^chcp/ { next }
        /^::/ { next }
        /^@echo/ { next }
        /^set / { next }
        /^$/ { next }
        {
            sub(/[ \t]*\^$/, "", $0)
            line=$0
            gsub(/[ \t]*\^[ \t]*/, " ", line)
            gsub(/%LISTS%/, "@LISTS@/", line)
            gsub(/%LUA%/, "@LUA@/", line)
            gsub(/%GameFilterTCP%/, "@GAME_FILTER_TCP@", line)
            gsub(/%GameFilterUDP%/, "@GAME_FILTER_UDP@", line)
            gsub(/%YoutubeWSOptions%/, "", line)
            gsub(/%YoutubeWSProfile%/, "@YOUTUBE_WS_PROFILE@", line)
            gsub(/%BIN%winws2\.exe/, "", line)
            if (line ~ /^--wf-tcp-out=/) next
            if (line ~ /^--wf-udp-out=/) next
            sub(/^[ \t]+/, "", line)
            if (length(line) > 0) print line
        }
    ' "$bat" >"$out"

    printf '%s\t%s\n' "$id" "$display" >>"$TSV"
done

/usr/bin/sort -t "$(printf '\t')" -k1,1 -o "$TSV" "$TSV"

echo "Applying Nimbus overrides..."
sh "$ROOT/tools/nimbus-overrides.sh" "$PAYLOAD"/strategies/*.conf.in
count=$(wc -l <"$TSV" | tr -d ' ')
echo "Done: $count strategies, lua, bin, lists."

echo "Checking strategy invariants..."
sh "$ROOT/macos/tests/conf-lib-test.sh"
