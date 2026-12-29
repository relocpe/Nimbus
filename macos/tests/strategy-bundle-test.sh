#!/bin/sh
# Static checks of the strategy bundle that ships in both apps (macos/Payload, plus windows/games).
# utunws2/winws2 --dry-run only parses options: it stops before loading lists, running lua and
# resolving blobs, so a missing .bin, a broken lua file or a typo in a blob name passes dry-run
# and breaks the engine only at start or on the first packet.
# Needs sh, awk, grep and luajit (brew install luajit).
set -u

HERE=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
ROOT="$HERE/../.."
PAYLOAD="$ROOT/macos/Payload"
GAMES="$ROOT/windows/games"

if ! command -v luajit >/dev/null 2>&1; then
    echo "luajit not found: brew install luajit"
    exit 1
fi

TMP=$(mktemp -d)
TAB=$(printf '\t')
trap 'rm -rf "$TMP"' EXIT
FAILED=0
PASSED=0

fail() {
    FAILED=$((FAILED + 1))
    printf 'FAIL %s\n' "$1"
}

pass() {
    PASSED=$((PASSED + 1))
}

check() {
    if [ "$2" = "$3" ]; then pass; else fail "$1: expected [$3], got [$2]"; fi
}

# shellcheck source=../Payload/conf-lib.sh
. "$PAYLOAD/conf-lib.sh"

# ---------------------------------------------------------------- strategies.tsv
# Both apps read the same strategies.tsv, so the list and the original Flowseal names
# are checked once here.
TSV="$PAYLOAD/strategies.tsv"
check 'strategies.tsv: no CR' "$(tr -cd '\r' <"$TSV" | wc -c | tr -d ' ')" 0
check 'strategies.tsv: every line is id<TAB>name' "$(awk -F "$TAB" 'NF != 2 || $1 == "" || $2 == ""' "$TSV" | grep -c .)" 0
check 'strategies.tsv: no duplicate ids' "$(cut -f1 "$TSV" | sort | uniq -d | grep -c .)" 0
check 'strategies.tsv: no duplicate names' "$(cut -f2 "$TSV" | sort | uniq -d | grep -c .)" 0

# original name from id: general-alt3 -> "general (ALT3)", general-simple-fake -> "general (SIMPLE FAKE)"
awk -F "$TAB" '
    NF == 2 {
        want = $1
        if (want != "general") {
            sub(/^general-/, "", want)
            want = toupper(want)
            gsub(/-/, " ", want)
            want = "general (" want ")"
        }
        if ($2 != want) printf "%s is named \"%s\", expected \"%s\"\n", $1, $2, want
    }
' "$TSV" >"$TMP/names"
if [ -s "$TMP/names" ]; then
    while IFS= read -r line; do fail "strategies.tsv: $line"; done <"$TMP/names"
else
    pass
fi

cut -f1 "$TSV" | sort >"$TMP/tsv-ids"
for FILE in "$PAYLOAD"/strategies/*.conf.in; do
    basename "$FILE" .conf.in
done | sort >"$TMP/file-ids"
if cmp -s "$TMP/tsv-ids" "$TMP/file-ids"; then
    pass
else
    fail "strategies.tsv and strategies/*.conf.in differ: $(diff "$TMP/tsv-ids" "$TMP/file-ids" | grep '^[<>]' | tr '\n' ' ')"
fi

check 'no applist in strategies' "$(grep -rl 'applist' "$PAYLOAD/strategies" "$PAYLOAD/conf-lib.sh" "$ROOT/windows/src/Nimbus.Core/EngineArguments.cs" "$ROOT/windows/src/Nimbus.Core/YoutubeWsModes.cs" 2>/dev/null | grep -c .)" 0

# ---------------------------------------------------------------- lua syntax
LUA_COUNT=0
for FILE in "$PAYLOAD"/lua/*.lua; do
    LUA_COUNT=$((LUA_COUNT + 1))
    if OUT=$(luajit -bl "$FILE" 2>&1 >/dev/null); then
        pass
    else
        fail "lua syntax $(basename "$FILE"): $OUT"
    fi
done
check 'lua files present' "$([ "$LUA_COUNT" -ge 6 ] && echo yes || echo no)" yes

# inline lua in --lua-init="..."
grep -h -- '--lua-init="' "$PAYLOAD"/strategies/*.conf.in | sed 's/^--lua-init="//; s/"[[:space:]]*$//' | sort -u >"$TMP/inline"
while IFS= read -r CODE; do
    [ -n "$CODE" ] || continue
    if OUT=$(luajit -e "assert(loadstring([==[$CODE]==]))" 2>&1); then
        pass
    else
        fail "inline lua-init syntax [$CODE]: $OUT"
    fi
done <"$TMP/inline"

# ---------------------------------------------------------------- blobs
# blobs.lua maps blob names to files in bin/
awk '
    /^local blobs = \{/ { t = 1; next }
    t && /^\}/ { t = 0 }
    t && match($0, /^[ \t]*[A-Za-z0-9_]+[ \t]*=[ \t]*"[^"]+"/) {
        line = $0
        sub(/^[ \t]*/, "", line)
        name = line; sub(/[ \t]*=.*$/, "", name)
        file = line; sub(/^[^"]*"/, "", file); sub(/".*$/, "", file)
        print name "\t" file
    }
' "$PAYLOAD/lua/blobs.lua" >"$TMP/blobmap"
check 'blobs.lua: blob table parsed' "$([ "$(grep -c . "$TMP/blobmap")" -ge 20 ] && echo yes || echo no)" yes
while IFS="$TAB" read -r NAME FILE; do
    if [ -s "$PAYLOAD/bin/$FILE" ]; then pass; else fail "blobs.lua: $NAME -> bin/$FILE is missing or empty"; fi
done <"$TMP/blobmap"

cut -f1 "$TMP/blobmap" >"$TMP/known-blobs"
# built into the engine
printf '%s\n' fake_default_tls fake_default_http fake_default_quic >>"$TMP/known-blobs"
# --blob=name:0xHEX or --blob=name:@file
grep -h '^--blob=' "$PAYLOAD"/strategies/*.conf.in | sed 's/^--blob=//; s/:.*//' | sed 's/[[:space:]]*$//' | while IFS= read -r NAME; do
    echo "$NAME"
done >>"$TMP/known-blobs"
grep -h '^--blob=.*:@' "$PAYLOAD"/strategies/*.conf.in | sed 's/^--blob=[^:]*:[+0-9]*@//; s/[[:space:]]*$//' | while IFS= read -r FILE; do
    [ -s "$PAYLOAD/bin/$(basename "$FILE")" ] || echo "MISSING $FILE"
done >"$TMP/blobfiles"
if [ -s "$TMP/blobfiles" ]; then fail "--blob file missing: $(tr '\n' ' ' <"$TMP/blobfiles")"; else pass; fi
# inline --lua-init="name=..."
sed 's/=.*//' "$TMP/inline" >>"$TMP/known-blobs"
sort -u "$TMP/known-blobs" -o "$TMP/known-blobs"

# ---------------------------------------------------------------- per strategy
BASE='/Library/Application Support/ZapretMac'
LISTS="$BASE/lists"

for FILE in "$PAYLOAD"/strategies/*.conf.in; do
    NAME=$(basename "$FILE" .conf.in)
    OUT=$(conf_assemble "$BASE" "$LISTS" "$LISTS/ipset-all.txt" "$FILE" ws-disorder)

    # files the assembled config points at
    printf '%s\n' "$OUT" | awk -v base="$BASE" -v lists="$LISTS" -v payload="$PAYLOAD" '
        /^--(hostlist|hostlist-exclude|ipset|ipset-exclude|lua-init)=/ {
            v = $0
            sub(/^--[a-z-]+=/, "", v)
            gsub(/"/, "", v)
            sub(/^@/, "", v)
            if (v !~ /^\//) next
            kind = $0; sub(/=.*$/, "", kind)
            if (index(v, lists "/") == 1) path = payload "/default-lists/" substr(v, length(lists) + 2)
            else if (index(v, base "/") == 1) path = payload "/" substr(v, length(base) + 2)
            else path = ""
            print kind "\t" v "\t" path
        }
    ' >"$TMP/refs"
    if [ ! -s "$TMP/refs" ]; then fail "$NAME: no file references found"; fi
    while IFS="$TAB" read -r KIND REF PATH_; do
        if [ -z "$PATH_" ]; then
            fail "$NAME: $KIND points outside the payload: $REF"
        elif [ ! -f "$PATH_" ]; then
            fail "$NAME: $KIND file missing: ${PATH_#$PAYLOAD/}"
        else
            pass
        fi
    done <"$TMP/refs"

    # lua functions used by lua-desync must come from a lua file this strategy loads
    LOADED="$TMP/loaded-$NAME"
    printf '%s\n' "$OUT" | sed -n 's/^--lua-init=@//p' | tr -d '"' | sed 's|.*/||' >"$LOADED"
    printf '%s\n' "$OUT" | sed -n 's/^--lua-desync=\([A-Za-z0-9_]*\).*/\1/p' | sort -u | while IFS= read -r FN; do
        FOUND=0
        while IFS= read -r LUA; do
            if grep -q "^function $FN(" "$PAYLOAD/lua/$LUA" 2>/dev/null; then FOUND=1; break; fi
        done <"$LOADED"
        [ "$FOUND" = 1 ] || echo "$FN"
    done >"$TMP/missing-fn"
    if [ -s "$TMP/missing-fn" ]; then
        fail "$NAME: lua-desync function not in loaded lua files: $(tr '\n' ' ' <"$TMP/missing-fn")"
    else
        pass
    fi

    # blob names must be defined by blobs.lua, --blob, inline lua-init or the engine
    printf '%s\n' "$OUT" | grep -oE '(^|:)(blob|seqovl_pattern|pattern)=[^:[:space:]]+' | sed 's/^:*[a-z_]*=//' | sort -u >"$TMP/used-blobs"
    UNKNOWN=$(grep -vxF -f "$TMP/known-blobs" "$TMP/used-blobs" | tr '\n' ' ')
    if [ -n "$UNKNOWN" ]; then fail "$NAME: unknown blob: $UNKNOWN"; else pass; fi
done

# ipset modes point at these files
for F in ipset-any.txt ipset-none.txt; do
    if [ -f "$PAYLOAD/$F" ]; then pass; else fail "missing $F"; fi
done

# Windows game presets
awk -F "$TAB" '!/^#/ && NF >= 3 { print $3 }' "$GAMES/games.tsv" | while IFS= read -r F; do
    [ -f "$GAMES/$F" ] || echo "$F"
done >"$TMP/missing-games"
if [ -s "$TMP/missing-games" ]; then fail "games.tsv: ipset missing: $(tr '\n' ' ' <"$TMP/missing-games")"; else pass; fi

# ---------------------------------------------------------------- list format
# The engine skips comments and empty lines and only logs a bad ip, so junk in a list
# silently drops entries instead of failing.
for LIST in "$PAYLOAD"/default-lists/*.txt "$PAYLOAD"/ipset-any.txt "$PAYLOAD"/ipset-none.txt "$GAMES"/*.txt; do
    REL=${LIST#"$ROOT/"}
    BASE_NAME=$(basename "$LIST")
    check "$REL: no CR" "$(tr -cd '\r' <"$LIST" | wc -c | tr -d ' ')" 0
    BOM=no
    [ "$(head -c 3 "$LIST" | od -An -tx1 | tr -d ' ')" = efbbbf ] && BOM=yes
    check "$REL: no BOM" "$BOM" no
    case "$BASE_NAME" in
        ipset*) KIND=ipset ;;
        *) KIND=hostlist ;;
    esac
    USER_LIST=0
    case "$BASE_NAME" in *-user.txt) USER_LIST=1 ;; esac
    awk -v kind="$KIND" -v user="$USER_LIST" '
        function bad_ip(s,    a, n, i, p, max) {
            if (s ~ /:/) {
                if (s !~ /^[0-9A-Fa-f:.]+(\/[0-9]+)?$/) return 1
                if (s ~ /\//) { p = s; sub(/^.*\//, "", p); if (p + 0 > 128) return 1 }
                return 0
            }
            if (s !~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+(\/[0-9]+)?$/) return 1
            n = split(s, a, /[.\/]/)
            for (i = 1; i <= 4; i++) if (a[i] + 0 > 255 || (length(a[i]) > 1 && a[i] ~ /^0/)) return 1
            if (n == 5 && (a[5] + 0 > 32 || (length(a[5]) > 1 && a[5] ~ /^0/))) return 1
            return 0
        }
        {
            line = $0
            if (line ~ /^[ \t]*$/) {
                # user lists ship as one empty line, that is the placeholder
                if (!user) print NR ": empty line"
                next
            }
            if (line ~ /^[ \t]/ || line ~ /[ \t]$/) print NR ": spaces around [" line "]"
            if (line ~ /^[#;]/) next
            if (seen[tolower(line)]++) print NR ": duplicate " line
            if (kind == "ipset") {
                if (bad_ip(line)) print NR ": not an ip or subnet [" line "]"
            } else {
                d = line
                sub(/^[\^!]+/, "", d)
                if (d !~ /^[A-Za-z0-9_]([A-Za-z0-9_.-]*[A-Za-z0-9_])?$/ || d ~ /\.\./) print NR ": not a hostname [" line "]"
            }
        }
    ' "$LIST" >"$TMP/list"
    if [ -s "$TMP/list" ]; then
        while IFS= read -r line; do fail "$REL:$line"; done <"$TMP/list"
    else
        pass
    fi
done

printf '%s passed, %s failed\n' "$PASSED" "$FAILED"
[ "$FAILED" -eq 0 ]
